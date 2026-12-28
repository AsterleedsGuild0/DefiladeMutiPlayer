extends SceneTree
# Run in an isolated Godot project, with a host and window JSONL after --.
# Loopback exercises the actual byte framing and session handler contract,
# not a Steam connection. Only local ephemeral UDP ports are opened.
const Plugin = preload("../dfl/plugins/battle_reports/main.gd")
const Events = preload("../dfl/plugins/battle_reports/events.gd")
const Channel = preload("../dfl/plugins/battle_reports/channel.gd")
const Wire = preload("../dfl/plugins/battle_reports/wire.gd")

class Session:
	var handlers := {}
	var clients := {2:{}, 3:{}}
	var socket := PacketPeerUDP.new()
	var bad_targets := 0
	var sent := 0
	var target: int
	func send(packet: StreamPeerBuffer, peer: int):
		if peer != target:
			bad_targets += 1
			return
		sent += 1
		assert(socket.put_packet(packet.data_array) == OK)
	func pump(from: int):
		while socket.get_available_packet_count() > 0:
			var buffer := StreamPeerBuffer.new()
			buffer.data_array = socket.get_packet()
			var slot := buffer.get_u8()
			assert(handlers.has(slot))
			handlers[slot].call(from, buffer)

class Authority:
	enum Msg { PLAY = 1 }
	static var role := 1
	static var session
	static func packet(slot):
		var b := StreamPeerBuffer.new()
		b.put_u8(slot)
		return b

class Member:
	enum Msg { PLAY = 1 }
	static var role := 2
	static var session
	static func packet(slot):
		return Authority.packet(slot)

class Notes:
	var messages := []
	func say(_id, text):
		messages.append(text)

func _endpoint(net, ticket: String):
	var p := Plugin.new()
	p._net = net
	p._events = Events
	p._wire_script = Wire
	p._channel_script = Channel
	p._ticket = ticket
	p._window = net == Member
	p._core = Notes.new()
	return p

func _rows(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	var result := []
	while file.get_position() < file.get_length():
		var data = JSON.parse_string(file.get_line())
		if data != null and (data.event in Events.EVENTS or data.event == "roster"):
			result.append(data)
	return result

func _initialize():
	_run.call_deferred()

func _run():
	var args := OS.get_cmdline_user_args()
	assert(args.size() == 2)
	assert(ProjectSettings.get_setting("application/config/name") != "Defilade")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Plugin.REPORTS))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Plugin.SEATS))
	var auth := Session.new()
	var guest := Session.new()
	Authority.session = auth
	Member.session = guest
	auth.target = 2
	guest.target = 1
	assert(auth.socket.bind(0,"127.0.0.1") == OK)
	assert(guest.socket.bind(0,"127.0.0.1") == OK)
	assert(guest.socket.set_dest_address("127.0.0.1", auth.socket.get_local_port()) == OK)
	assert(auth.socket.set_dest_address("127.0.0.1", guest.socket.get_local_port()) == OK)
	var key := Crypto.new().generate_random_bytes(12).hex_encode()
	var worker = _endpoint(Authority, key)
	var window = _endpoint(Member, key)
	var missing = _endpoint(Member, "")
	worker._own_ticket = key
	window._own_ticket = "000000000000000000000000"
	assert(not worker.needs_match(null))
	var host_rows := _rows(args[0])
	var member_rows := _rows(args[1])
	assert(host_rows[0].role == "host" and member_rows[0].role == "client")
	missing._observed(member_rows[0])
	assert(missing._channel == null and guest.handlers.is_empty())
	missing.free()
	var conflict := Channel.new()
	guest.handlers[Channel.SLOT] = _initialize
	conflict.setup(Member, Wire.new(), false, key, window._received)
	conflict.tick(1)
	conflict.stop()
	assert(guest.handlers[Channel.SLOT] == _initialize and guest.sent == 0)
	guest.handlers.clear()
	worker._observed(host_rows[0])
	var start_file: String = worker._out.get_path()
	worker._channel.tick(0)
	assert(auth.sent == 0)
	window._observed(member_rows[0])
	for row in member_rows:
		if row.event == "roster":
			window._observed(row)
	assert(not window._seats.is_empty())
	# The owner's roster travels by local file; the remote roster is its own.
	var owner = _endpoint(Member, key)
	owner._own_ticket = key
	owner._seats = window._seats
	owner._child = OS.get_process_id()
	owner._local_names()
	owner.free()
	worker._local_names()
	# Establish a subscriber before feeding the terminal event. Late HELLOs
	# after a host has started draining are deliberately ignored.
	for i in 40:
		worker._channel.tick(50 * (i + 1))
		window._channel.tick(50 * (i + 1))
		auth.pump(2)
		guest.pump(1)
		if window._out != null:
			break
		await process_frame
	assert(window._out != null)
	var path: String = window._out.get_path()
	var count := 1
	for i in range(1,host_rows.size()):
		var row: Dictionary = host_rows[i]
		if row.event == "roster":
			if row.sides.is_empty() or not row.sides[0].has("player_slots"):
				continue
			row = {"event":"occupancy", "sides":row.sides, "sim_time":row.sim_time}
		var clean := Events.project(row)
		assert(not clean.is_empty())
		for private_key in ["nickname", "xz", "last_hit", "recent_hit", "player", "elapsed_ms"]:
			assert(not JSON.stringify(clean).contains('"' + private_key + '"'))
		worker._observed(row)
		count += 1
	for step in 1600:
		worker._channel.tick(50 * (step + 41))
		window._channel.tick(50 * (step + 41))
		auth.pump(2)
		guest.pump(1)
		if window._channel._wire._cursor == count:
			break
		if step % 40 == 39:
			await process_frame
	assert(auth.bad_targets == 0 and guest.bad_targets == 0 and guest.sent > 0 and auth.sent > 0)
	assert(window._channel._wire._cursor == count)
	Authority.session = Session.new()
	worker._channel.tick(999999)
	assert(Authority.session.handlers.is_empty() and auth.handlers.is_empty())
	worker._reset()
	window._reset()
	assert(auth.handlers.is_empty() and guest.handlers.is_empty())
	var left := _rows(start_file)
	var right := _rows(path)
	assert(left.size() == count + 1 and right.size() == left.size())
	assert(left == right)
	print("LOOPBACK rows=",count," + local roster; host packets=",auth.sent," guest packets=",guest.sent," unsolicited=0")
	print("HOST_FILE=", ProjectSettings.globalize_path(start_file))
	print("CLIENT_FILE=", ProjectSettings.globalize_path(path))
	worker.free()
	window.free()
	auth.socket.close()
	guest.socket.close()
	Authority.session = null
	Member.session = null
	quit(0)
