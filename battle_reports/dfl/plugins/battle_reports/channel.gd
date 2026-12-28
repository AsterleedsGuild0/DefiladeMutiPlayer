extends RefCounted

# StreamPeerBuffer framing used by the game's session. No RPC overrides,
# connection management, Steam callback pumping or broadcast to vanilla peers.
const SLOT := 97
const MAGIC := 0x42520101
const MAX_BYTES := 4096
var _session
var _attached := false
var _net
var _host := false
var _wire
var _blocked := false
var _closed := false
var _in_at := 0
var _in_count := 0

func setup(net, wire, host: bool, ticket: String, sink: Callable) -> void:
	_net = net
	_wire = wire
	_host = host
	_wire.setup(host, ticket, _send, sink)

func append(row: Dictionary) -> bool:
	return not _closed and _wire.append(row)

func begin_drain() -> void:
	if not _closed:
		_wire.begin_drain()

func draining(now: int) -> bool:
	return not _closed and _current() and _wire.draining(now)

func _owns_slot() -> bool:
	return is_instance_valid(_session) and _session.get("handlers") is Dictionary and _session.handlers.get(SLOT) == _receive

func stop() -> void:
	if _owns_slot():
		_session.handlers.erase(SLOT)
	if _wire != null:
		_wire.stop()
	_wire = null
	_session = null
	_closed = true

func _current() -> bool:
	return _owns_slot() and _net.get("session") == _session and _net.get("role") == (1 if _host else 2)

func _allowed(peer: int) -> bool:
	if not _host:
		return peer == 1
	return peer > 1 and _session.clients.has(peer)

func tick(now: int) -> void:
	if _closed:
		return
	var current = _net.get("session")
	if not is_instance_valid(current):
		return
	if not _attached:
		_session = current
		_attached = true
	elif not is_instance_valid(_session) or _session != current:
		# A different native connection can reuse the exact same peer ids.
		# Only a new battle may attach a channel to it.
		stop()
		return
	if _blocked:
		return
	if not _owns_slot():
		var msgs = _net.get_script_constant_map().get("Msg")
		if not msgs is Dictionary or SLOT in msgs.values() or not _session.get("handlers") is Dictionary or _session.handlers.has(SLOT) or not _session.has_method("send") or not _net.has_method("packet") or (_host and not _session.get("clients") is Dictionary):
			_blocked = true
			push_warning("[battle_reports] Channel unavailable. Recording locally only.")
			return
		_session.handlers[SLOT] = _receive
	if not _current():
		return
	var peers := []
	if _host:
		for id in _session.clients:
			if id is int and id > 1:
				peers.append(id)
	else:
		peers.append(1)
	_wire.tick(peers, now)

func _send(peer: int, payload: Dictionary) -> void:
	if not _current() or not _allowed(peer):
		return
	var data := JSON.stringify(payload).to_utf8_buffer()
	if data.size() > MAX_BYTES:
		return
	var packet = _net.call("packet", SLOT)
	if not packet is StreamPeerBuffer:
		return
	packet.put_u32(MAGIC)
	packet.put_u16(data.size())
	packet.put_data(data)
	_session.send(packet, peer)

func _receive(peer: int, packet: StreamPeerBuffer) -> void:
	if not _current() or not _allowed(peer) or packet.get_available_bytes() < 8 or packet.get_u32() != MAGIC:
		return
	var n := packet.get_u16()
	if n < 2 or n > MAX_BYTES or n != packet.get_available_bytes():
		return
	var now := Time.get_ticks_msec()
	if now >= _in_at:
		_in_at = now + 1000
		_in_count = 0
	if _in_count >= 256:
		return
	_in_count += 1
	var data := packet.get_data(n)
	if data[0] != OK:
		return
	var parsed := JSON.new()
	if parsed.parse(data[1].get_string_from_utf8()) == OK and parsed.data is Dictionary:
		_wire.receive(peer, parsed.data)
