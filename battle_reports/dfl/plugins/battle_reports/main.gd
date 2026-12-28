extends Node

const ID := "battle_reports"
const REPORTS := "user://battle_reports/rounds"
const SEATS := "user://battle_reports/seats"
const CAP := "battle_reports_v1"
const WINDOW := "DFL_BATTLE_REPORTS_V1"
const NET := "res://scripts/core/net.gd"
const LOBBY := "res://scripts/core/net_lobby.gd"
const SPLIT := "res://scripts/core/mp_split.gd"
const GRACE_MS := 6000

var _core
var _net
var _lobby
var _split
var _capture
var _events
var _wire_script
var _channel_script
var _channel
var _window := true
var _enabled := true
var _own_ticket := ""
var _ticket := ""
var _room := 0
var _owner := 0
var _hosting := false
var _in_battle := false
var _deadline := 0
var _next_sample := 0
var _next_tick := 0
var _next_seats := 0
var _out: FileAccess
var _seats := {}
var _published := ""
var _child := 0
var _broken := false
var _started := 0

func needs_match(_room_state) -> bool:
	return false

func start(core) -> void:
	_core = core
	_window = core._in_window
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dir: String = core.dir_of(ID)
	_wire_script = load(dir.path_join("wire.gd"))
	_channel_script = load(dir.path_join("channel.gd"))
	_events = load(dir.path_join("events.gd"))
	var capture = load(dir.path_join("capture.gd"))
	if not capture or not capture.can_instantiate() or not _events or not _events.can_instantiate():
		core.problem(ID, "Capture unavailable")
		return
	for path in [REPORTS, SEATS]:
		if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path)) != OK:
			core.problem(ID, "Cannot create local battle report folder")
			return
	_enabled = not FileAccess.file_exists(dir.path_join("LOCAL_ONLY")) and _wire_script and _wire_script.can_instantiate() and _channel_script and _channel_script.can_instantiate()
	if _window:
		# Like DFL_WINDOW, this process-local value is inherited by the split host.
		_own_ticket = Crypto.new().generate_random_bytes(12).hex_encode()
		OS.set_environment(WINDOW, _own_ticket)
	else:
		_own_ticket = OS.get_environment(WINDOW)
		if _valid(_own_ticket):
			_ticket = _own_ticket
	_net = load(NET)
	_lobby = load(LOBBY)
	_split = load(SPLIT)
	_capture = capture.new()
	if not _capture.setup(dir, _window, _observed):
		_capture = null
		core.problem(ID, "Cannot load battle collector")
		return
	core.say(ID, "Local recording ready; optional session sync: %s" % _enabled)

func _valid(value) -> bool:
	return value is String and value.length() == 24 and value.is_valid_hex_number(false)

# Member metadata is only a capability beacon. Never use lobby chat for data.
# Read the current owner's own key, not shared data left by a previous owner.
func _discover(lobby) -> void:
	if not is_instance_valid(lobby) or not lobby.in_lobby():
		_room = 0
		_owner = 0
		_ticket = ""
		return
	var link = lobby.get("link")
	if not is_instance_valid(link) or not link.has_method("member_data") or not link.has_method("set_member_data"):
		_ticket = ""
		return
	var room: int = lobby.lobby
	var id = link.owner_of(room) if link.has_method("owner_of") else lobby.get("owner_id")
	var owner: int = id if id is int else 0
	var changed := room != _room or _owner != owner
	_room = room
	_owner = owner
	_ticket = ""
	if owner <= 0:
		return
	if lobby.i_am_owner() and owner == link.my_id:
		if changed:
			_own_ticket = Crypto.new().generate_random_bytes(12).hex_encode()
			OS.set_environment(WINDOW, _own_ticket)
		_ticket = _own_ticket
		if _enabled and (changed or link.member_data(room, owner, CAP) != _ticket):
			link.set_member_data(room, CAP, _ticket)
	elif _enabled:
		var advertised = link.member_data(room, owner, CAP)
		if _valid(advertised):
			_ticket = advertised

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _capture == null or now < _next_tick:
		return
	_next_tick = now + 50
	if now >= _next_sample:
		_next_sample = now + 250
		var lobby = _lobby.get("i")
		if _window and (not _in_battle or _ticket.is_empty()):
			_discover(lobby)
		_capture.tick(get_node_or_null("/root/Main"), _net, lobby)
		if _in_battle:
			if _window and not _hosting and _channel == null and not _broken:
				_connect_report()
			if now >= _next_seats:
				_next_seats = now + 1000
				_local_names()
	if _deadline > 0 and now >= _deadline and (_channel == null or not _channel.draining(now)):
		_reset()
	if _channel != null:
		_channel.tick(now)

func _child_pid() -> int:
	var mp = _split.get("i") if is_instance_valid(_split) else null
	return int(mp.child_pid) if is_instance_valid(mp) and mp.get("child_pid") is int else 0

func _connect_report() -> void:
	if not _enabled or not _valid(_ticket):
		return
	if not _hosting and _ticket == _own_ticket and _child > 0:
		return # The authoritative file is already local. No loopback replay.
	_channel = _channel_script.new()
	_channel.setup(_net, _wire_script.new(), _hosting, _ticket, _received)

func _observed(raw: Dictionary) -> void:
	if raw.event == "begin":
		_reset()
		_hosting = raw.role == "host"
		_in_battle = true
		_started = int(Time.get_unix_time_from_system())
		_child = _child_pid() if _window else OS.get_process_id()
		_connect_report()
	elif raw.event == "roster":
		if _window and raw.get("available") == true and raw.get("players", []).size() > 0:
			_seats = raw
			_local_names()
			if _out != null:
				_store(raw)
		if not _hosting or raw.get("sides", []).is_empty() or not raw.sides[0].has("player_slots"):
			return
		raw = {"event":"occupancy", "sides":raw.sides, "sim_time":raw.sim_time}
	if raw.event not in _events.EVENTS:
		return
	if _hosting and not _broken:
		if raw.event == "end":
			_local_names()
		var row: Dictionary = _events.project(raw)
		if row.is_empty():
			_failed()
		else:
			_store(row)
			if _channel != null and not _channel.append(row):
				_core.say(ID, "Sync limit reached; local recording continues")
				_channel.stop()
				_channel = null
	if raw.event == "end":
		_in_battle = false
		_deadline = Time.get_ticks_msec() + GRACE_MS
		if _channel != null:
			_channel.begin_drain()
		if _window:
			_room = 0
			_ticket = ""

func _received(raw: Dictionary) -> bool:
	if _broken or _hosting:
		return false
	var row: Dictionary = _events.project(raw)
	if row.is_empty() or (row.event == "begin") != (_out == null):
		_failed()
		return false
	_store(row)
	return not _broken

func _failed() -> void:
	_broken = true
	_core.say(ID, "Report event or disk write failed; recording left incomplete")
	if _hosting and _channel != null:
		_channel.stop()
		_channel = null
	_close_file()

func _store(row: Dictionary) -> void:
	if _broken:
		return
	if row.event == "begin":
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		var path := REPORTS.path_join("%s_%s_%d_%d.jsonl" % [stamp, "host" if _hosting else "received", OS.get_process_id(), Time.get_ticks_msec()])
		_out = FileAccess.open(path, FileAccess.WRITE)
		if _out == null:
			_failed()
			return
		_core.say(ID, "Recording " + path)
	if _out == null:
		return
	if not _out.store_line(JSON.stringify(row)):
		_failed()
		return
	if row.event == "begin" and not _seats.is_empty() and not _out.store_line(JSON.stringify(_seats)):
		_failed()
		return
	if not _hosting or row.event in ["begin", "roster", "end"]:
		_out.flush()
		if _out.get_error() != OK:
			_failed()
			return
	if row.event == "end":
		_close_file()

# Steam names are collected by each player's own window, never by a peer.
# The local headless host resolves its roster by inherited window nonce + child
# PID, not timestamps, relative player indices, Steam IDs or the newest file.
func _local_names() -> void:
	if _out != null:
		_out.flush()
	if not _valid(_own_ticket):
		return
	if _window:
		if _hosting or _ticket != _own_ticket or _seats.is_empty():
			return
		if _child <= 0:
			_child = _child_pid()
		if _child <= 0:
			return
		var text := JSON.stringify(_seats)
		if text == _published:
			return
		var file := FileAccess.open(_seats_path(), FileAccess.WRITE)
		if file != null:
			file.store_string(text)
			file.close()
			_published = text
	elif _hosting and _out != null and FileAccess.file_exists(_seats_path()):
		var path := _seats_path()
		if FileAccess.get_modified_time(path) < _started - 2:
			return
		var text := FileAccess.get_file_as_string(path)
		if text == _published or text.length() > 65536:
			return
		var parsed := JSON.new()
		if parsed.parse(text) == OK and parsed.data is Dictionary and parsed.data.get("event") == "roster":
			_store(parsed.data)
			_published = text

func _seats_path() -> String:
	return SEATS.path_join("%s_%d.json" % [_own_ticket, _child])

func _close_file() -> void:
	if _out != null:
		_out.close()
		_out = null

func _reset() -> void:
	if _channel != null:
		_channel.stop()
		_channel = null
	_close_file()
	_seats = {}
	_published = ""
	_in_battle = false
	_broken = false
	_deadline = 0

func _exit_tree() -> void:
	if _capture != null:
		_capture.close("unload")
	_reset()
	if _window and not _own_ticket.is_empty():
		OS.unset_environment(WINDOW)
