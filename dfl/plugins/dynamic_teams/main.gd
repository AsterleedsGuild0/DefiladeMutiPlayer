extends Node
const ID := "dynamic_teams"
const LIMIT_KEY := "dynamic_team_limit"
var _room := 0
var _local_limit := 8
const DEFAULT_LIMITS := [4, 6, 10]
var map_limits := DEFAULT_LIMITS
var _seats: Script
var _config: String
var _last_slots := 0
var _scroll_positions := [0, 0]
var _last_layout := 0
var _layout_pending := false
var _page_offset := 0
const MATCH_SEATS := "res://scripts/core/match_seats.gd"
const USERS := ["res://scripts/core/net_lobby.gd", "res://scripts/ui/lobby_page.gd", "res://scripts/ui/seats_page.gd", "res://scripts/core/game.gd"]

var _core


const COLOUR := "res://scripts/core/player_colour.gd"

func early(core) -> void:
	_core = core
	var folder: String = core.dir_of(ID)
	_config = folder.path_join("../../dynamic_teams.json").simplify_path()
	# Do not load game scripts before override: the seat and colour scripts refer
	# to each other and their users cache the first copy they see.
	for path in [MATCH_SEATS, COLOUR, NET, RTS_LOBBY, SPLIT, ECONOMY, "res://scripts/core/net_command.gd",
			"res://scripts/logistics/supply_net.gd", "res://scripts/logistics/front_start.gd"] + USERS:
		if not ResourceLoader.exists(path):
			_disable("missing " + path)
			return
	if ResourceLoader.has_cached(MATCH_SEATS) or ResourceLoader.has_cached(COLOUR):
		_disable("seat or colour scripts already in use")
		return
	_seats = load(folder.path_join("match_seats.gd"))
	var colour_file := folder.path_join("player_colour.gd")
	var colours := load(colour_file) as Script
	if _seats == null or not _seats.can_instantiate() or colours == null or not colours.can_instantiate():
		_disable("cannot load seat or colour scripts")
		return
	_seats.configure(3)
	colours.take_over_path(COLOUR)
	var why: String = core.override(ID, MATCH_SEATS, folder.path_join("match_seats.gd"), USERS)
	colours.take_over_path(colour_file)
	if why == "":
		why = core.override(ID, COLOUR, colour_file, [])
	if why == "":
		why = _check_interfaces(colours, folder)
	if why != "":
		# DFL keeps already-resolved references. Keep those limited to native
		# layouts and restore the original paths for subsequent loads.
		_seats.expanded = false
		if _seats.real != null:
			_seats.real.take_over_path(MATCH_SEATS)
		if colours.real != null:
			colours.real.take_over_path(COLOUR)
		_disable(why)
		return
	_reload_limit()
	core.say(ID, "Multiplayer interfaces ready")


func _disable(reason: String) -> void:
	_core.problem(ID, "Team expansion disabled: " + reason)
	# During early() DFL has not attached nodes or built its peer manifest yet.
	# A disabled client must not advertise a matching copy to an expanded host.
	_core.plugins.erase(ID)
	queue_free()


func _check_interfaces(colours: Script, folder: String) -> String:
	var checks := [
		[_seats.real, {"valid": 2, "fit": 2, "book": 6, "seat_session": 3, "seat_name": 2, "seats": 2}, []],
		[colours.real, {"deal_seats": 3, "dealt": 2, "seat_of": 2, "seat_force": 1}, []],
		[load(NET), {"host": 3, "is_client": 0}, ["clients", "side_forces", "ai_forces", "max_peers"]],
		[load(NET_LOBBY), {"can_start": 0, "fit_members": 0, "front_seats": 0, "seats_now": 0,
			"rts": 0, "front_game": 0, "i_am_owner": 0, "in_lobby": 0}, ["lobby", "link", "seats", "colours"]],
		[load(RTS_LOBBY), {"layout": 1, "set_layout": 2, "step_bots": 2}, []],
		[load(SPLIT), {"ensure": 1, "_on_outer_in": 1}, ["active", "_links"]],
		[load("res://scripts/core/net_command.gd"), {"_host_call": 2, "_args_ok": 3, "_apply_state": 3}, []],
		[load("res://scripts/logistics/front_start.gd"), {"give": 2}, []],
		[load(ECONOMY), {"_train": 2, "earn": 4, "cap_of": 2, "order": 3, "publish": 1}, []],
	]
	for check in checks:
		var script := check[0] as Script
		if script == null or not script.can_instantiate():
			return "unavailable multiplayer script"
		var methods: Dictionary = check[1]
		for method in script.get_script_method_list():
			var n: int = methods.get(method.name, -1)
			if n >= method.args.size() - method.default_args.size() and n <= method.args.size():
				methods.erase(method.name)
		if not methods.is_empty():
			return "%s incompatible methods: %s" % [script.resource_path, methods.keys()]
		var fields: Array = check[2]
		if not fields.is_empty():
			for field in script.get_script_property_list():
				fields.erase(field.name)
			if not fields.is_empty():
				return "%s missing fields: %s" % [script.resource_path, fields]
	if not "session" in load(NET) or not "i" in load(NET_LOBBY) or not "i" in load(SPLIT):
		return "missing network or lobby singleton"
	# Compile the actual extensions before allowing anyone to select a large
	# layout. The engine also checks the signatures of their inherited methods.
	for file in ["front_lobby", "army_orders", "more_links", "more_room", "front_economy",
			"front_supply", "front_commander", "front_zones", "front_reserve"]:
		var extension := load(folder.path_join(file + ".gd")) as Script
		if extension == null or not extension.can_instantiate():
			return "incompatible " + file
	return ""


# While this player hosts a lobby for four a side or more: out of the public list, because without this plugin the game
# can't seat them, and room for all the others in the match. Friends come in by invitation. Any other format gets the game's own values back.
const NET_LOBBY := "res://scripts/core/net_lobby.gd"
const RTS_LOBBY := "res://scripts/modes/rts_lobby.gd"
const NET := "res://scripts/core/net.gd"
const LISTED := "defilade"
const UNLISTED := "defilade_dynamic_teams"

var _left := 0.0
var _peers_before := -1


func _reload_limit() -> void:
	var json := JSON.new()
	var value = null
	if json.parse(FileAccess.get_file_as_string(_config)) == OK and json.data is Dictionary:
		var team = json.data.get("team")
		if team is Dictionary:
			value = team.get("max_size")
	if (value is float or value is int) and value >= 3 and value <= _seats.MOST_SEATS and value == int(value):
		_local_limit = int(value)
		var settings = json.data.get("map", {})
		var limits := []
		if settings is Dictionary:
			for tier in ["small", "medium", "large"]:
				var cap = settings.get(tier + "_max_team_size", DEFAULT_LIMITS[limits.size()])
				if not (cap is float or cap is int) or cap < 3 or cap > _seats.MOST_SEATS or cap != int(cap):
					break
				limits.append(int(cap))
		if limits.size() == 3:
			map_limits = limits
		else:
			_core.say(ID, "Invalid map limits; keeping %s" % [map_limits])
	else:
		_core.say(ID, "Invalid team.max_size (3..%d); keeping %d" % [_seats.MOST_SEATS, _local_limit])
	_seats.configure(_local_limit)


func _sync_room(lobby) -> void:
	var room: int = lobby.lobby if lobby.in_lobby() else 0
	if room != _room:
		_room = room
		_page_offset = 0
		_scroll_positions.fill(0)
		_seats.configure(_local_limit)
		if room != 0 and lobby.i_am_owner():
			_reload_limit()
			_core.say(ID, "Host limit: %dv%d" % [_local_limit, _local_limit])
	if room == 0:
		return
	var remote := str(lobby.link.lobby_data(room, LIMIT_KEY)).to_int()
	if lobby.i_am_owner():
		if remote != _seats.limit:
			lobby.link.set_lobby_data(room, LIMIT_KEY, str(_seats.limit))
	elif remote >= 3 and remote <= _seats.MOST_SEATS and remote != _seats.limit:
		_seats.configure(remote)


func _ready() -> void:
	if _core._in_window:
		get_tree().node_added.connect(_on_list_added)


# LobbyPage replaces the seat panels on every refresh. Coalesce both columns
# during construction, before the containers are drawn at their full height.
func _on_list_added(node: Node) -> void:
	if _layout_pending or not node is VBoxContainer or not node.get_parent() is MarginContainer:
		return
	var game = get_node_or_null("/root/Main")
	if game == null or game.tester_menu == null:
		return
	var page = game.tester_menu.get("_lobby_page")
	if is_instance_valid(page) and page.is_ancestor_of(node):
		_layout_pending = true
		_fit_lists.call_deferred(page)


func _process(delta: float) -> void:
	if not _core._in_window:
		make_room()
	var game = get_node_or_null("/root/Main")
	fit_war(game)
	if game != null and game.net_game != null and game.net_game.command != null:
		var command = game.net_game.command
		if command.get_instance_id() != _command_id:
			_command_id = command.get_instance_id()
			if not _fit(command, "army_orders.gd"):
				_core.problem(ID, "Cannot check multiplayer army ownership")
	_left -= delta
	if _left > 0.0:
		return
	_left = 0.25
	_check_hqs(get_node_or_null("/root/Main"))
	var lobby = load(NET_LOBBY).get("i")
	if lobby != null and is_instance_valid(lobby):
		_fit(lobby, "front_lobby.gd")
		_sync_room(lobby)
		watch(lobby, load(NET).get("session"))


# Preserve the game's seat controls and callbacks. The lobby rebuilds its
# panels when a player changes seats, so keep the offset for each side.
func _fit_lists(page) -> void:
	_layout_pending = false
	if not is_instance_valid(page) or not page.is_inside_tree():
		return
	var lobby = load(NET_LOBBY).get("i")
	if not is_instance_valid(lobby) or not lobby.in_lobby():
		return
	var size := big_side(lobby)
	if size != _last_layout:
		_last_layout = size
		_scroll_positions.fill(0)
	if not lobby.rts() and not lobby.front_game():
		return
	if _page_offset > 0:
		var containers = page.find_children("*", "ScrollContainer", false, false)
		if not containers.is_empty():
			var outer: ScrollContainer = containers[0]
			outer.sort_children.connect(_restore_page.bind(outer, _page_offset), CONNECT_ONE_SHOT)
			outer.queue_sort()
		_page_offset = 0
	if lobby.i_am_owner() and page.has_method("rebuild"):
		_bind_arrows(page, lobby)
	if size <= 5:
		return
	var side := 0
	for list in page.find_children("*", "VBoxContainer", true, false):
		if not list.get_parent() is MarginContainer or list.get_child_count() < size:
			continue
		var first = list.get_child(0)
		if not first is Button or not list.get_child(size - 1) is Button:
			continue
		# Keep the original column and its bot selector stationary. Only
		# the seat buttons belong to the scrolling viewport.
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		var seats := VBoxContainer.new()
		var gap: int = list.get_theme_constant("separation")
		seats.add_theme_constant_override("separation", gap)
		seats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var height: float = first.get_combined_minimum_size().y
		scroll.custom_minimum_size = Vector2(first.custom_minimum_size.x, height * 5 + gap * 4)
		scroll.add_child(seats)
		for i in size:
			list.get_child(0).reparent(seats, false)
		list.add_child(scroll)
		list.move_child(scroll, 0)
		_restore_scroll(scroll, side)
		side += 1
		if side == 2:
			break


# The game's two arrow buttons both forward to the same forward-only
# callback. Keep the row itself intact, including keyboard activation.
func _bind_arrows(page, lobby) -> void:
	var side := 0
	for row in page.find_children("*", "Button", true, false):
		var team: bool = row.text == "Teams"
		if not team and row.text != "Bots on this side":
			continue
		for arrow in row.get_children():
			if not arrow is Button or arrow.text not in ["‹", "›"]:
				continue
			for connection in arrow.pressed.get_connections():
				if connection.callable.get_method() == &"_press":
					arrow.pressed.disconnect(connection.callable)
					var direction := -1 if arrow.text == "‹" else 1
					arrow.pressed.connect(_adjust.bind(page, lobby, -1 if team else side, direction))
		if not team:
			side += 1


func _adjust(page, lobby, side: int, direction: int) -> void:
	if not lobby.in_lobby() or not lobby.i_am_owner():
		return
	var containers = page.find_children("*", "ScrollContainer", false, false)
	_page_offset = containers[0].scroll_vertical if not containers.is_empty() else 0
	var rules = load(RTS_LOBBY)
	if side < 0:
		if lobby.rts():
			var layouts: Array = _seats.LAYOUTS
			var index := layouts.find(rules.layout(lobby))
			rules.set_layout(lobby, layouts[posmod(index + direction, layouts.size())])
		elif lobby.front_game():
			var n: int = 2 + posmod(lobby.front_seats() - 2 + direction, _seats.limit - 1)
			lobby.link.set_lobby_data(lobby.lobby, lobby.KEY_FRONT_SEATS, str(n))
			lobby.fit_members()
			page.rebuild()
		return
	var bots = rules if lobby.rts() else lobby.FRONT_BOTS
	if direction > 0:
		bots.step_bots(lobby, side)
		return
	# Native additions fill from the last free seat towards the first.
	var picks = bots.bots(lobby)
	for seat in lobby.seats_now():
		if lobby.side_of(seat) == side and seat in picks:
			picks.erase(seat)
			if lobby.rts():
				bots._put_bots(lobby, picks)
			else:
				bots._put(lobby, picks)
			lobby.fit_members()
			return


func _restore_page(outer: ScrollContainer, offset: int) -> void:
	outer.scroll_vertical = offset


func _restore_scroll(scroll: ScrollContainer, side: int) -> void:
	var bar := scroll.get_v_scroll_bar()
	# The two columns finish layout independently. An early assignment
	# would be clamped to zero while the content still fits the panel.
	if bar.page <= 0 or bar.max_value <= bar.page:
		scroll.sort_children.connect(_restore_scroll.bind(scroll, side), CONNECT_ONE_SHOT)
		return
	scroll.scroll_vertical = _scroll_positions[side]
	bar.value_changed.connect(_remember_scroll.bind(side, scroll))


func _remember_scroll(value: float, side: int, scroll: ScrollContainer) -> void:
	if scroll.is_visible_in_tree() and scroll.get_v_scroll_bar().max_value > scroll.get_v_scroll_bar().page:
		_scroll_positions[side] = int(value)


# Matches with more than eight people. Their battle runs in a process of its own, which everybody reaches through the host's
# window: both ends have a limit of eight.
const SPLIT := "res://scripts/core/mp_split.gd"

## In the window, while still in the lobby: fitting it later would cut off what it is in the middle of.
func more_links(game, slots: int) -> void:
	var split := load(SPLIT)
	if game == null or split == null:
		return
	if split.get("i") == null and slots > 8:
		split.ensure(game)
	var one = split.get("i")
	if is_instance_valid(one) and not one.active:
		if slots > 8 and not _fit(one, "more_links.gd"):
			_core.problem(ID, "no more than eight people can join a match")
		if "joiner_limit" in one:
			one.joiner_limit = maxi(7, slots - 1)


## In the battle's process, before it opens for the others.
func make_room() -> void:
	var session = load(NET).get("session")
	if session != null and is_instance_valid(session) and session.get_script() == load(NET) and session.clients.is_empty():
		_fit(session, "more_room.gd")


func _fit(object, file: String) -> bool:
	return _core.refit(object, load(_core.dir_of(ID).path_join(file)))


## Only four a side or more needs everybody to have this plugin.
func needs_match(lobby) -> bool:
	return big_side(lobby) > 0


## How many a side, if it is more than the game has itself, else 0.
func big_side(lobby) -> int:
	var lay := Vector2i.ZERO
	if lobby.rts():
		lay = load(RTS_LOBBY).layout(lobby)
	elif lobby.front_game():
		lay = Vector2i(2, lobby.front_seats())
	return lay.y if lay.x == 2 and lay.y > 3 else 0


func watch(lobby, session) -> void:
	var slots := big_side(lobby) * 2 if lobby.in_lobby() and lobby.i_am_owner() else 0
	var ours := slots > 0
	if slots != _last_slots:
		_last_slots = slots
		OS.set_environment("DYNAMIC_TEAM_SLOTS", str(slots))
		more_links(get_node_or_null("/root/Main"), slots)
	if lobby.in_lobby() and lobby.i_am_owner():
		var now: String = lobby.link.lobby_data(lobby.lobby, "game")
		if ours and now == LISTED:
			lobby.link.set_lobby_data(lobby.lobby, "game", UNLISTED)
		elif not ours and now == UNLISTED:
			lobby.link.set_lobby_data(lobby.lobby, "game", LISTED)
	if session == null:
		return
	var joiners := slots - 1
	if ours and session.max_peers != joiners:
		if _peers_before < 0:
			_peers_before = session.max_peers
		session.max_peers = joiners
	elif not ours and _peers_before >= 0:
		session.max_peers = _peers_before
		_peers_before = -1


const ECONOMY := "res://scripts/logistics/campaign_economy.gd"
var _war = null                    # weak: the war whose economy has been looked at
var _checked_supply := 0
var _command_id := 0

# Check the actual starting roster, not the lobby capacity. Never move an
# existing HQ: its supply road, digger and garrison already reference it.
func _check_hqs(game) -> void:
	if game == null or not is_instance_valid(game.supply):
		return
	var supply = game.supply
	if supply.get_instance_id() == _checked_supply or supply.fobs.is_empty():
		return
	var session = load(NET).get("session")
	if session == null or session.side_forces.size() < 2:
		return
	_checked_supply = supply.get_instance_id()
	if load(NET).is_client() or session.side_forces.max() <= 3 or game.get("campaign") != null:
		return
	var expected := [session.side_forces[0], session.side_forces[1]]
	# Leave StartBase and its cached references intact. Only repair after lay() returns.
	if supply.fobs.size() < expected[0] + expected[1]:
		var opening = load(_core.dir_of(ID).path_join("start_base.gd"))
		opening.repair(game, expected, _core)
	var counts := [0, 0]
	for base in supply.fobs:
		if base.team in [0, 1]:
			counts[base.team] += 1
	_core.say(ID, "Starting HQs: %s expected %s" % [counts, expected])
	if counts[0] >= expected[0] and counts[1] >= expected[1]:
		return
	var message := "Missing starting HQs: %d/%d West, %d/%d East. Restart with another map or fewer players." % [counts[0], expected[0], counts[1], expected[1]]
	_core.say(ID, message)
	if _core._in_window and DisplayServer.get_name() != "headless":
		var layer := CanvasLayer.new()
		layer.layer = 100
		var warning := Label.new()
		warning.text = message
		warning.add_theme_color_override("font_color", Color.ORANGE)
		warning.add_theme_constant_override("outline_size", 5)
		layer.add_child(warning)
		add_child(layer)
		warning.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		warning.position.y = 48
		get_tree().create_timer(20).timeout.connect(layer.queue_free)

## Called every frame, so that a Frontlines war with four armies or more on a side is fitted before anything in it is counted.
func fit_war(game) -> void:
	var campaign = game.get("campaign") if game != null else null
	var war = campaign.get("war") if campaign != null else null
	if war == null or _war != null and _war.get_ref() == war:
		return
	var session = load(NET).get("session")
	if session == null or session.side_forces.size() != 2 or session.side_forces.max() < 4:
		return
	var economy = war.system("economy")
	if economy == null or economy.get_script().resource_path != ECONOMY:
		return
	var front: bool = economy.onemap() and not game.cfg.front_defend
	if front and not is_instance_valid(game.supply):
		return
	_war = weakref(war)
	if not _fit(economy, "front_economy.gd"):
		_core.problem(ID, "Frontlines economy could not be fitted")
		return
	economy.open_more(front)
	for force in range(3, session.side_forces.max()):
		_kit_for(war, economy, force)
	if not front or load(NET).is_client():
		return
	if session.side_forces[0] != session.side_forces[1]:
		if _fit(game.supply, "front_supply.gd"):
			game.supply.shares = economy.shares
			economy.deliveries = weakref(game.supply)
		else:
			_core.problem(ID, "Cannot balance shared Frontlines deliveries")
	_start_bots(war, economy, session)


func _start_bots(war, economy, session) -> void:
	var deployed := [{}, {}]
	for unit in war.units:
		if unit.force >= 0:
			deployed[unit.side][unit.force] = true
	var zones = war.system("frontzones")
	for side in 2:
		var total: int = session.side_forces[side]
		var mask: int = session.ai_forces[side] if side < session.ai_forces.size() else 0
		var controllers := 0
		if mask != 0 and war.ai_buys(side):
			var commander = war.commanders[side]
			if _fit(commander, "front_commander.gd"):
				commander.assign_bots(mask, total)
				controllers = commander.armies.size()
				economy.managed[side] = controllers > 0
			else:
				_core.problem(ID, "Cannot assign Frontlines BOT commanders")
		_core.say(ID, "Frontlines side %d: armies %d/%d, AI mask %d, BOT controllers %d, regional generals %d, supply %.2f, manpower %.2f, shared income x%.3f" % [
			side, deployed[side].size(), total, mask, controllers, war.commanders[side].names.size(),
			economy.amount(side, "supply", 0), economy.amount(side, "manpower", 0), economy.shares[side]])
	if not economy.managed.has(true):
		return
	if zones != null and not _fit(zones, "front_zones.gd"):
		_core.problem(ID, "Cannot assign Frontlines BOT construction")
	var reserve = war.system("frontreserve")
	if reserve != null and not _fit(reserve, "front_reserve.gd"):
		_core.problem(ID, "Cannot assign Frontlines BOT deployments")


## The game gives each army its first vehicles, up to the third. This has it give the first army's again for each army past
## that, one row further along each time.
func _kit_for(war, economy, force: int) -> void:
	var rows := {}
	for unit in war.units:
		rows.get_or_add(Vector2i(unit.side, unit.force), []).append(unit.pos)
	var sides := [0, 1].filter(func(s): return economy.purses(s) > force and rows.has(Vector2i(s, 2)) and not rows.has(Vector2i(s, force)))
	if sides.is_empty():
		return
	var had: Array = war.units.duplicate()
	load("res://scripts/logistics/front_start.gd").give(war, [1, 1])
	var at := {}
	for unit in war.units.duplicate():
		if had.has(unit):
			continue
		if not unit.side in sides:
			war.units.erase(unit)
			war._by_id.erase(unit.id)
			continue
		var n: int = at.get(unit.side, 0)
		at[unit.side] = n + 1
		var second: Array = rows[Vector2i(unit.side, 1)]
		var third: Array = rows[Vector2i(unit.side, 2)]
		unit.force = force
		if n < second.size() and n < third.size():
			var step: Vector2 = third[n] - second[n]
			var target: Vector2 = third[n] + step * (force - 2)
			unit.pos = war._clamp(target)
			# Map edges can clamp successive rows onto the same point.
			if unit.pos != target:
				var across := step.orthogonal()
				for offset in range(1, force + 1):
					var candidate = war._clamp(third[n] + across * offset)
					if not war.units.any(func(other): return other != unit and other.pos == candidate):
						unit.pos = candidate
						break
