extends SceneTree

const Wire = preload("../dfl/plugins/battle_reports/wire.gd")

var host := Wire.new()
var client := Wire.new()
var up := []
var down := []
var received := []
var now := 0
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _queue(peer: int, payload: Dictionary, expected: int, queue: Array) -> void:
	_check(peer == expected, "sent to an unsubscribed or wrong peer")
	var text := JSON.stringify(payload)
	_check(text.to_utf8_buffer().size() <= 4096, "packet exceeds adapter byte limit")
	queue.append(JSON.parse_string(text))


func _save(row: Dictionary) -> bool:
	received.append(row)
	return true


func _start(key := "same lobby") -> void:
	up.clear()
	down.clear()
	received.clear()
	host.setup(true, key, _queue.bind(2, down), Callable())
	client.setup(false, key, _queue.bind(1, up), _save)


func _tick(active := [2, 3], server := [1]) -> void:
	host.tick(active, now)
	client.tick(server, now)
	now += 50


func _exchange(steps: int) -> void:
	for i in steps:
		_tick()
		for packet in up:
			host.receive(2, packet)
		up.clear()
		for packet in down:
			client.receive(1, packet)
		down.clear()


func _handshake() -> void:
	_start()
	host.append({"event": "begin"})
	host.append({"event": "end"})
	_tick([2, 3], [])
	_check(up.is_empty() and down.is_empty(), "contacted absent host or unsolicited client")
	_tick()
	var hello: Dictionary = up.pop_front()
	host.receive(9, hello)
	var wrong := hello.duplicate()
	wrong.key = "another room"
	host.receive(2, wrong)
	_tick()
	_check(down.is_empty(), "wrong-room or inactive HELLO caused a reply")
	# Drop first HELLO and first OFFER; retries must not leak data before ACK.
	for i in 10:
		_tick()
	host.receive(2, up.pop_front())
	_tick()
	var offer: Dictionary = down.pop_front()
	for i in 10:
		_tick()
	_check(down.is_empty(), "host pushed data before subscription confirmation")
	host.receive(2, up.pop_front())
	_tick()
	client.receive(1, down.pop_front())
	_tick()
	var ack: Dictionary = up.pop_front()
	wrong = ack.duplicate()
	wrong.host = "wrong"
	host.receive(2, wrong)
	host.receive(3, ack)
	_tick()
	_check(down.is_empty(), "ACK accepted for a wrong host or without HELLO")
	host.receive(2, ack)
	host.receive(2, hello)  # a delayed retry must not displace due data
	_tick()
	var data: Dictionary = down.pop_front()
	_check(data.op == "data", "duplicate HELLO starved subscribed peer")
	client.receive(2, data)
	for seq in [null, -1, 0.5, "0", 1, 16385, []]:
		wrong = data.duplicate()
		if seq == null:
			wrong.erase("seq")
		else:
			wrong.seq = seq
		client.receive(1, wrong)
	for bad in [[], [{"event": "begin"}, {"event": "chat"}], [{"event": "begin"}, 1], [{"event": "end"}]]:
		wrong = data.duplicate()
		wrong.rows = bad
		client.receive(1, wrong)
	_check(received.is_empty(), "spoofed, gapped or malformed batch partly delivered")
	_tick()
	host.receive(2, up.pop_front())
	for i in 8:
		_tick()
	client.receive(1, down.pop_front())
	_tick()
	up.clear()  # lose final ACK
	_exchange(12)
	_check(received == [{"event": "begin"}, {"event": "end"}], "lost-ACK retry duplicated or omitted rows")
	# The same lobby key must not admit old offers, old ACKs or old data.
	_start()
	host.append({"event": "begin", "round": "new"})
	_tick()
	client.receive(1, offer)
	client.receive(1, data)
	host.receive(2, hello)
	_tick()
	_check(up.size() == 1 and received.is_empty(), "old stream crossed client setup")
	down.clear()
	host.receive(2, ack)
	_tick()
	_check(down.is_empty(), "old ACK crossed host setup")
	_exchange(10)
	_check(received == [{"event": "begin", "round": "new"}], "replay prevented fresh subscription")


func _reconnect() -> void:
	_start("\n".repeat(128))
	host.append({"event": "begin"})
	_exchange(6)
	_tick([], [])
	for i in 52:
		host.append({"event": "aar_down", "n": i})
	_tick()
	_check(down.is_empty(), "peer ID reuse retained subscription")
	_exchange(5)  # HELLO -> OFFER -> ACK -> first batch -> ACK
	# Lose a whole batch, then make the next send carry the missing prefix.
	host.append({"event": "vehicle_loss", "kind": "甲".repeat(1000)})
	host.append({"event": "end"})
	_tick()
	_check(not down.is_empty(), "expected an outstanding batch")
	down.clear()
	_exchange(20)
	_check(received.size() == 55, "reconnect lost the prefix or final batch")
	if received.size() == 55:
		for i in 52:
			_check(received[i + 1].n == i, "replay out of order")
		_check(received.back().event == "end", "end was not last")
	client.stop()
	host.stop()
	_exchange(50)
	_check(received.size() == 55, "stopped stream delivered rows")


func _overflow() -> void:
	_start()
	host.append({"event": "begin"})
	_check(not host.append({"event": "aar_hull", "kind": "甲".repeat(1024)}), "oversize row accepted")
	_check(not host.append({"event": "end"}), "truncated stream advertised completion")
	_exchange(10)
	_check(received == [{"event": "begin"}], "overflow did not preserve the exact prefix")


func _traffic() -> void:
	_start()
	var replies := []
	host.setup(true, "same lobby", func(peer, _packet): replies.append(peer), Callable())
	var peers := [2, 3, 4, 5, 6, 7, 8, 9, 10]
	_tick(peers)
	var hello: Dictionary = up.pop_front()
	for peer in peers:
		for i in 50:
			host.receive(peer, hello)
	_check(replies.is_empty(), "HELLO flood triggered immediate sends")
	_tick(peers)
	host.tick(peers, now - 1)
	_check(replies.size() <= 4, "tick send budget exceeded")
	_tick(peers)
	_tick(peers)
	replies.sort()
	_check(replies == peers, "queued HELLOs were amplified or a peer was starved")


func _refused() -> void:
	_start()
	var sink := func(row):
		received.append(row.event)
		return row.event != "soldier_death"
	client.setup(false, "same lobby", _queue.bind(1, up), sink)
	for event in ["begin", "soldier_death", "vehicle_loss", "end"]:
		host.append({"event": event})
	_exchange(5)
	now += 450
	_tick()
	_check(not down.is_empty() and down.front().seq == 0, "rejected row acknowledged to host")
	client.receive(1, down.pop_front())
	_tick()
	_check(received == ["begin", "soldier_death"] and up.is_empty(), "sink failure replayed or skipped rows")
	_exchange(50)
	_check(received == ["begin", "soldier_death"], "failed sink silently resubscribed")


func _capacity() -> void:
	_start()
	var peers := range(3, 48)
	peers.append(2)
	_tick(peers)
	var hello: Dictionary = up.pop_front()
	var invalid := hello.duplicate()
	invalid.client = ""
	for peer in peers:
		host.receive(peer, invalid)
	host.receive(2, hello)
	_tick(peers)
	_check(down.size() == 1 and down.front().op == "offer", "nonparticipants exhausted subscriber slots")


func _drain() -> void:
	_start()
	host.append({"event": "begin"})
	_exchange(6)
	# Make each batch fill its byte budget so this outlasts the inactivity limit.
	var label := "x".repeat(1550)
	for i in 96:
		host.append({"event": "occupancy", "n": i, "slots": label})
	host.append({"event": "end"})
	var late := Wire.new()
	late.setup(false, "same lobby", _queue.bind(1, up), _save)
	late.tick([1], now)
	var hello: Dictionary = up.pop_front()
	host.receive(3, hello)  # pending, not confirmed
	host.begin_drain()
	client.begin_drain()
	host.receive(3, hello)
	_exchange(165)
	_check(host.draining(now) and client.draining(now), "progressing replay timed out")
	_exchange(55)
	_check(received.size() == 98 and received.back().event == "end", "drain truncated the replay")
	_check(not host.draining(now) and not client.draining(now), "finished replay retained the channel")


func _stalled() -> void:
	_start()
	host.append({"event": "begin"})
	_exchange(4)
	_tick()
	var ack: Dictionary = up.pop_front()
	host.receive(2, ack)
	host.append({"event": "end"})
	host.begin_drain()
	client.begin_drain()
	_check(host.draining(now) and client.draining(now), "unacknowledged end closed immediately")
	for i in 9:
		now += 1000
		host.receive(2, ack)
		_tick()
	_check(not host.draining(now) and not client.draining(now), "duplicate ACKs extended stalled drain")


func _initialize() -> void:
	_handshake()
	_reconnect()
	_overflow()
	_traffic()
	_refused()
	_capacity()
	_drain()
	_stalled()
	print("wire cases: %d failures" % failures)
	quit(1 if failures else 0)
