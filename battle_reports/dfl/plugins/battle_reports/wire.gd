extends RefCounted
## Optional report stream. The adapter gates setup on host capability, authenticates
## peer IDs and limits JSON bytes before parsing. Nothing is sent from receive().

const PACKET_BYTES := 4096
# Reserve 1 KiB for the envelope, including a fully JSON-escaped 128-byte key.
const BATCH_BYTES := PACKET_BYTES - 1024
const BATCH_ROWS := 24
const MAX_ROWS := 16384
const MAX_BYTES := 4 * 1024 * 1024
const MAX_PEERS := 32
const SENDS_PER_TICK := 4
const TICK_MS := 50
const RETRY_MS := 400
const HEARTBEAT_MS := 2000
const LEASE_MS := 8000
const VERSION := "aar1"


class Subscription:
	var pending := ""  # HELLO, not permission to send rows
	var offered := ""
	var client := ""   # confirmed by ACK of our current host nonce
	var expires := 0
	var cursor := 0    # first row not cumulatively acknowledged
	var sent := 0      # exclusive end of the single outstanding batch
	var retry_at := 0


var _host := false
var _key := ""
var _nonce := ""
var _send: Callable
var _deliver: Callable
var _now := 0
var _next_tick := 0
var _sealed := false
var _drain := false

# Host replay history, shared by all subscribers.
var _rows: Array[Dictionary] = []
var _sizes := PackedInt32Array()
var _bytes := 0
var _active := []
var _peers: Dictionary[int, Subscription] = {}
var _turn := 0

# Client state survives a temporary disconnect but never a fresh setup().
var _connected := false
var _server := ""
var _cursor := 0
var _hello_at := 0
var _ack := false
var _accepted := false
var _progress_at := 0


func setup(host: bool, match_key: String, send: Callable, deliver: Callable) -> void:
	stop()
	if match_key.is_empty() or match_key.to_utf8_buffer().size() > 128:
		return
	if not send.is_valid() or (not host and not deliver.is_valid()):
		return
	_host = host
	_key = match_key
	_nonce = Crypto.new().generate_random_bytes(12).hex_encode()
	_send = send
	_deliver = deliver


func stop() -> void:
	_key = ""
	_nonce = ""
	_send = Callable()
	_deliver = Callable()
	_now = 0
	_next_tick = 0
	_sealed = false
	_drain = false
	_rows.clear()
	_sizes.clear()
	_bytes = 0
	_active = []
	_peers.clear()
	_turn = 0
	_connected = false
	_server = ""
	_cursor = 0
	_hello_at = 0
	_ack = false
	_accepted = false
	_progress_at = 0


# No new subscribers once the local battle ends. During drain, only actual
# cursor progress extends the deadline; duplicate ACKs cannot keep it alive.
func begin_drain() -> void:
	if _drain or _key.is_empty():
		return
	_drain = true
	_progress_at = _now
	for peer in _peers.keys():
		var sub := _peers[peer]
		if sub.client.is_empty():
			_peers.erase(peer)
		else:
			sub.pending = ""
			sub.offered = ""
			sub.expires = _now + LEASE_MS


func draining(now_ms: int) -> bool:
	if not _drain:
		return false
	if _host:
		for peer in _peers:
			var sub := _peers[peer]
			if now_ms < sub.expires and (sub.cursor < _rows.size() or not _sealed):
				return true
		return false
	if _server.is_empty() or now_ms >= _progress_at + LEASE_MS:
		return false
	# Stay available for a lost final ACK even if the initial grace has elapsed.
	return not _sealed or _ack or now_ms < _progress_at + 2 * RETRY_MS


# Rows have already passed the adapter's allowlist and must not be mutated.
# Freeze on overflow: never skip a row and then imply completion with an end.
func append(row: Dictionary) -> bool:
	if not _host or _key.is_empty() or _sealed:
		return false
	if _rows.size() >= MAX_ROWS or not _valid_row(row, _rows.size()):
		_sealed = true
		return false
	var size := JSON.stringify(row).to_utf8_buffer().size()
	if size > BATCH_BYTES or _bytes + size > MAX_BYTES:
		_sealed = true
		return false
	_sizes.append(size)
	_rows.append(row)
	_bytes += size
	_sealed = row.event == "end"
	return true


func _valid_row(row, index: int) -> bool:
	if not row is Dictionary or not row.get("event") is String:
		return false
	if index == 0:
		return row.event == "begin"
	return row.event in ["occupancy", "aar_down", "aar_hull", "soldier_death", "soldier_recovered", "vehicle_loss", "end"]


func receive(peer: int, payload: Dictionary) -> void:
	if _key.is_empty() or not payload.get("v") is String or payload.v != VERSION:
		return
	if not payload.get("key") is String or payload.key != _key or not payload.get("op") is String:
		return
	if not payload.get("client") is String:
		return
	if _host:
		if peer > 1 and _active.has(peer):
			_control(peer, payload)
	elif peer == 1 and _connected and payload.client == _nonce:
		_stream(payload)


func _valid_nonce(value) -> bool:
	return value is String and value.length() == 24 and value.is_valid_hex_number(false)


func _sequence(packet: Dictionary) -> int:
	var n = packet.get("seq")  # JSON decodes numbers as floats.
	if (n is int or n is float) and n >= 0 and n <= MAX_ROWS and int(n) == n:
		return int(n)
	return -1


func _control(peer: int, packet: Dictionary) -> void:
	if packet.op == "hello":
		if _drain or packet.size() != 4 or not _valid_nonce(packet.client):
			return
		if not _peers.has(peer):
			if _peers.size() >= MAX_PEERS:
				return
			_peers[peer] = Subscription.new()
			_peers[peer].expires = _now + LEASE_MS
		_peers[peer].pending = packet.client
		return
	if packet.op != "ack" or packet.size() != 6 or not packet.get("host") is String or packet.host != _nonce:
		return
	if not _peers.has(peer):
		return
	var sub := _peers[peer]
	var n := _sequence(packet)
	if n < 0 or n > _rows.size() or packet.client.is_empty():
		return
	var previous := sub.cursor
	if sub.client != packet.client:
		if sub.offered != packet.client:
			return
		# A returning client may already have a prefix from this host instance.
		sub.client = packet.client
		sub.sent = n
		sub.cursor = n
	elif n < sub.cursor or n > sub.sent:
		return
	else:
		sub.cursor = n
	if sub.offered == packet.client:
		sub.offered = ""
	if not _drain or sub.cursor > previous:
		sub.expires = _now + LEASE_MS


func _stream(packet: Dictionary) -> void:
	if not _valid_nonce(packet.get("host")):
		return
	if packet.op == "offer" and packet.size() == 5:
		# A lobby can persist across battles. Never change hosts mid-file.
		if _server.is_empty() or packet.host == _server:
			_server = packet.host
			_ack = true
		return
	if packet.op != "data" or packet.size() != 7 or packet.host != _server or _accepted:
		return
	var n := _sequence(packet)
	var rows = packet.get("rows")
	if n < 0 or not rows is Array or rows.is_empty() or rows.size() > BATCH_ROWS or n + rows.size() > MAX_ROWS:
		return
	if n != _cursor or _sealed:
		_ack = true  # Duplicates and gaps both need the current cumulative ACK.
		return
	for i in rows.size():
		if not _valid_row(rows[i], n + i) or (rows[i].event == "end" and i + 1 != rows.size()):
			return
	_accepted = true
	for row in rows:
		var committed = _deliver.call(row)
		if not committed is bool or not committed:
			# The sink may already contain a prefix. Never replay or skip it.
			stop()
			return
		_cursor += 1
		_sealed = row.event == "end"
	_progress_at = _now
	_ack = true


func tick(peers: Array, now_ms: int) -> void:
	if _key.is_empty():
		return
	_now = now_ms
	if _host:
		_active = peers
		for peer in _peers.keys():
			if not peers.has(peer) or _now >= _peers[peer].expires:
				_peers.erase(peer)
	elif not peers.has(1):
		_connected = false
		_hello_at = 0
		_ack = false
		return
	if _now < _next_tick:
		return
	_next_tick = _now + TICK_MS
	if _host:
		_pump(_peers.keys())
	else:
		_poll()


func _poll() -> void:
	_connected = true
	_accepted = false
	if _ack:
		_ack = false
		_hello_at = _now + (HEARTBEAT_MS if _cursor else RETRY_MS)
		_send.call(1, {"v": VERSION, "op": "ack", "key": _key, "client": _nonce, "host": _server, "seq": _cursor})
	elif not _sealed and _now >= _hello_at:
		_hello_at = _now + RETRY_MS
		_send.call(1, {"v": VERSION, "op": "hello", "key": _key, "client": _nonce})


func _pump(peers: Array) -> void:
	var budget := SENDS_PER_TICK
	for i in peers.size():
		_turn = _turn % peers.size()
		var id = peers[_turn]
		_turn += 1
		if _serve(id, _peers[id]):
			budget -= 1
			if budget == 0:
				break


func _serve(peer: int, sub: Subscription) -> bool:
	# A periodic HELLO can coincide with every service slot under load.
	# For a confirmed client, due data is itself a reply; don't starve it.
	var due := not sub.client.is_empty() and sub.cursor < _rows.size() and (sub.cursor == sub.sent or _now >= sub.retry_at)
	if due and sub.pending == sub.client:
		sub.pending = ""
	if not sub.pending.is_empty():
		sub.offered = sub.pending
		sub.pending = ""
		_send.call(peer, {"v": VERSION, "op": "offer", "key": _key, "client": sub.offered, "host": _nonce})
		return true
	if not due:
		return false
	if sub.cursor == sub.sent:
		var remaining := BATCH_BYTES
		var limit := mini(sub.cursor + BATCH_ROWS, _rows.size())
		while sub.sent < limit and _sizes[sub.sent] <= remaining:
			remaining -= _sizes[sub.sent] + 1  # comma before the next row
			sub.sent += 1
	sub.retry_at = _now + RETRY_MS
	_send.call(peer, {"v": VERSION, "op": "data", "key": _key, "client": sub.client, "host": _nonce,
		"seq": sub.cursor, "rows": _rows.slice(sub.cursor, sub.sent)})
	return true
