extends "../../lobby.gd"
const CAPACITY := "res://scripts/core/match_seats.gd"
const COLOURS := "res://scripts/core/player_colour.gd"

# Skirmish HQs are placed by StartBase, not by the Frontlines vehicle kit.
# Ground IDs and size indices are for build 27690032.
func _hq_limit(rules, limits: Array) -> int:
	match rules.ground(self):
		8:
			return limits[clampi(rules.gen(self).size, 0, 2)]
		11:
			# Eastern Front Village: 460, 600, 860, 1680, 2240 metres.
			return [3, 3, 4, limits[1], limits[2]][rules.size(self)]
		13:
			return limits[2]
		5, 7, 9:
			return limits[1]
		_:
			return limits[0]

func can_start() -> String:
	if i_am_owner() and in_lobby():
		var size: int = front_seats() if front_game() else 0
		if rts():
			var layout: Vector2i = load("res://scripts/modes/rts_lobby.gd").layout(self)
			size = layout.y if layout.x == 2 else 0
		if size > load(CAPACITY).limit:
			return "Select a team size within the host limit."
		if size > 3 and dfl_matching == null:
			return "Waiting for Dynamic Teams version check."
		if size > 3 and rts():
			var limits: Array = dfl_matching.core.plugins.dynamic_teams.node.map_limits
			var cap := _hq_limit(load("res://scripts/modes/rts_lobby.gd"), limits)
			if size > cap:
				return "HQ spacing: choose a larger map or reduce teams to %dv%d." % [cap, cap]
	return super.can_start()

func front_seats() -> int:
	if link != null and in_lobby():
		var n := str(link.lobby_data(lobby, KEY_FRONT_SEATS)).to_int()
		if n > 3 and n <= load(CAPACITY).MOST_SEATS:
			return n
	return super.front_seats()

func step_front_seats() -> void:
	var now := front_seats()
	if now < 3:
		super.step_front_seats()
	elif i_am_owner():
		link.set_lobby_data(lobby, KEY_FRONT_SEATS, str(now + 1) if now < load(CAPACITY).limit else "2")
		fit_members()

func step_my_colour(dir: int) -> void:
	var seat := my_seat()
	if seat == "" or not two_sides():
		super.step_my_colour(dir)
		return
	var side: int = side_of(seat)
	var taken := _taken_but(seat)
	var base: int = side * load(COLOURS).SEATS
	var count := maxi(6, seats_now().size() >> 1)
	var at: int = my_colour() - base
	for i in count:
		at = posmod(at + (1 if dir >= 0 else -1), count)
		if not taken.has(at + base):
			link.set_member_data(lobby, "colour", str(at + base))
			_read_members()
			if i_am_owner():
				_settle_colours()
			return

## A colour of the other side, left from before changing seats, doesn't count.
func my_colour() -> int:
	var seat := my_seat()
	var n: int = super.my_colour()
	if seat == "" or not two_sides():
		return n
	var said := str(link.member_data(lobby, link.my_id, "colour"))
	if said.is_valid_int():
		n = said.to_int()
	var colours = load(COLOURS)
	return n if colours.side_has(side_of(seat), n) else colours.dealt(side_of(seat), force_of(seat))

func _taken_but(seat: String) -> Dictionary:
	var out := {}
	for s in seats_now():
		if s != seat and int(seats.get(s, 0)) != 0 and side_of(s) == side_of(seat) and colour_at(s) >= 0:
			out[colour_at(s)] = true
	return out

## The host deals the colours: people get what they asked for, whoever has it already first, and an army whose own colour is
## taken gets a free one. Every seat gets one, bots too: the lobby page shows a seat without in the game's old side colour.
## The game's own stops at ten colours and leaves people the other side's.
func _settle_colours() -> void:
	if not two_sides():
		super._settle_colours()
		return
	if not i_am_owner():
		return
	var pc = load(COLOURS)
	var out := {}
	for side in 2:
		var ours: Array = seats_now().filter(func(s): return side_of(s) == side)
		var base: int = side * pc.SEATS
		var free := range(base, base + maxi(6, ours.size()))
		var asked := {}
		for s in ours:
			var who := int(seats.get(s, 0))
			var said := str(link.member_data(lobby, who, "colour")) if who != 0 else ""
			if said.is_valid_int() and said.to_int() in free:
				asked[s] = said.to_int()
		var first: Array = asked.keys().filter(func(s): return colours.get(s, -1) == asked[s])
		for s in first + asked.keys():
			if not out.has(s) and asked[s] in free:
				out[s] = asked[s]
				free.erase(asked[s])
		var rest: Array = ours.filter(func(s): return not out.has(s))
		var moved := []
		for s in rest:
			var own: int = pc.dealt(side, force_of(s))
			if own in free:
				out[s] = own
				free.erase(own)
			else:
				moved.append(s)
		for s in moved:
			out[s] = free.pop_front()
	if out != colours or str(link.lobby_data(lobby, "colours")) != pc.picks_text(out):
		colours = out
		link.set_lobby_data(lobby, "colours", pc.picks_text(out))

func two_sides() -> bool:
	return seats_now().all(func(s): return s[0] in ["w", "e"])
