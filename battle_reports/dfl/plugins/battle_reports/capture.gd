extends RefCounted

const LOCAL := "user://battle_reports/local"
const ROSTER_MS := 1000

var active := false
var role := ""
var _window := false
var _sink: Callable
var _script: Script
var _battle
var _game: Node
var _round := 0
var _next_roster := 0


func setup(dir: String, window: bool, sink: Callable) -> bool:
	_window = window
	_sink = sink
	_script = load(dir.path_join("battle.gd")) as Script
	if _script == null or not _script.can_instantiate() or not sink.is_valid():
		_script = null
		return false
	return true


func tick(game: Node, net, lobby) -> void:
	if _script == null:
		return
	if not is_instance_valid(game):
		close("game_unavailable")
		return
	if active and game != _game:
		close("arena_changed")
	if game.get("match_over") == true:
		close("ended")
		return
	if active and not _battle.same_arena(game):
		close("arena_changed")
	var mode = net.get("role") if is_instance_valid(net) else null
	if mode not in [1, 2] or not is_instance_valid(game.get("arena")) or (
			game.get("_menu_in_match") != true and game.get("_menu_backdrop") == true):
		close("menu")
		return
	var current := "host" if mode == 1 else "client"
	if active and current != role:
		close("role_changed")
	var now := Time.get_ticks_msec()
	if not active or now >= _next_roster:
		_next_roster = now + ROSTER_MS
		var session = net.get("session")
		var state := _layout(game, session, current)
		if not active:
			_game = game
			role = current
			active = true
			_battle = _script.new()
			_battle.begin(_local_path(), game, state, _window, _sink)
		if _window:
			var menu = game.get("tester_menu")
			var page = menu.get("_lobby_page") if is_instance_valid(menu) else null
			if is_instance_valid(page) and is_instance_valid(page.get("lobby")):
				lobby = page.get("lobby")
		_battle.roster(game, lobby if _window else null, session, state)
	_battle.poll(game)


func close(reason: String) -> void:
	if not active:
		return
	# The sink still sees the outgoing role while the last native rows and end run.
	_battle.finish(_game if is_instance_valid(_game) else null, reason)
	_battle = null
	_game = null
	active = false
	role = ""


func _local_path() -> String:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOCAL)) != OK:
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var prefix := "%s_%s_%d" % [stamp, "window" if _window else "worker", OS.get_process_id()]
	var path := ""
	while path.is_empty() or FileAccess.file_exists(path):
		_round += 1
		path = LOCAL.path_join("%s_%03d.jsonl" % [prefix, _round])
	return path


func _layout(game: Node, session, current: String) -> Dictionary:
	var state := {"role":current}
	var cfg = game.get("cfg")
	var teams = cfg.get("teams") if is_instance_valid(cfg) else null
	if not teams is int or teams < 1 or teams > 32:
		return state
	if _window and cfg.get("spectator") != true:
		var team = game.get("player_team")
		var slot = game.get("player_force")
		if team is int and team >= 0 and team < teams and slot is int and slot >= 0:
			state.local_seat = [team, slot]
	var supply = game.get("supply")
	var wallets = supply.get("supply") if is_instance_valid(supply) else null
	if not (wallets is Array or wallets is PackedFloat32Array or wallets is PackedFloat64Array or wallets is PackedInt32Array or wallets is PackedInt64Array):
		return state
	if wallets.size() < teams or not supply.has_method("forces_of"):
		return state
	var masks = session.get("ai_forces") if is_instance_valid(session) else null
	var has_masks := masks is Array or masks is PackedInt32Array or masks is PackedInt64Array or masks is PackedByteArray
	var sides := []
	for team in teams:
		var count = supply.forces_of(team)
		if not count is int or count < 0 or count > 63:
			return state
		var side := {"forces":count}
		var mask = masks[team] if has_masks and team < masks.size() else null
		if mask is int and mask >= 0:
			var bots := []
			for slot in count:
				if mask & (1 << slot):
					bots.append(slot)
			side.ai_slots = bots
		sides.append(side)
	state.sides = sides
	if current == "host" and is_instance_valid(session):
		_host_slots(game.get("net_game"), session.get("clients"), state)
	return state


# The split worker has no local seat. Record occupied forces, not connection IDs.
func _host_slots(ng, clients, state: Dictionary) -> void:
	if not clients is Dictionary or not is_instance_valid(ng) or not ng.has_method("team_of_peer") or not ng.has_method("force_of_peer"):
		return
	if ng.has_method("lobby_waiting") and ng.lobby_waiting():
		return
	var sides: Array = state.sides
	for side in sides:
		side.player_slots = []
	if state.has("local_seat"):
		var seat: Array = state.local_seat
		if seat[1] < sides[seat[0]].forces:
			sides[seat[0]].player_slots.append(seat[1])
	for peer in clients:
		if not peer is int or peer <= 1:
			continue
		var entry = clients[peer]
		if entry is Dictionary and (entry.get("watching") == true or entry.get("spectator") == true):
			continue
		var team = ng.team_of_peer(peer)
		var slot = ng.force_of_peer(peer)
		if team is int and team >= 0 and team < sides.size() and slot is int and slot >= 0 and slot < sides[team].forces:
			sides[team].player_slots.append(slot)
	for side in sides:
		side.player_slots.sort()
