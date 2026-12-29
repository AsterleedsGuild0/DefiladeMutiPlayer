extends "res://scripts/logistics/front_zones.gd"

const UNIT := preload("res://scripts/logistics/campaign_unit.gd")
const LOGISTICS := preload("res://scripts/logistics/campaign_logistics.gd")

# The native zone scheduler checks the side's construction limits. Rotate
# first choice so that scarce sites don't always go to the lowest seat.
var first := [0, 0]

func _ai_build(side: int) -> void:
	var commander = war.commanders[side]
	if not "armies" in commander:
		super._ai_build(side)
		return
	var bots: Array = commander.armies.values()
	var economy = war.system("economy")
	var home: Vector2 = war.front.depots[side]
	var previous: int = UNIT.ordering_force
	var cost := ceilf(LOGISTICS.BUILD_LOAD / LOGISTICS.LOAD) * LOGISTICS.RUN_PRICE
	for offset in bots.size():
		if have(side) >= limit():
			break
		var bot = bots[(first[side] + offset) % bots.size()]
		if economy.amount(side, "supply", bot.force) < cost + commander.building_budget(bot.force):
			continue
		UNIT.ordering_force = bot.force
		var start: int = bot.objective if bot.objective >= 0 else bot.force
		for j in zones.size():
			var zi := (start + j) % zones.size()
			if not fob_in(zi, side).is_empty() or _units_in(zi, 1 - side) > 0:
				continue
			if _build_for(side, bot, zones[zi], home):
				break
	UNIT.ordering_force = previous
	first[side] = (first[side] + 1) % bots.size()

func _build_for(side: int, bot, zone: Dictionary, home: Vector2) -> bool:
	var center: Vector2 = zone.pos
	var angle := (home - center).angle()
	for i in 17:
		var radius: float = 0.0 if i == 0 else zone.r * (0.4 if i <= 8 else 0.75)
		var at := center + Vector2.from_angle(angle + (i - 1) * TAU / 8.0) * radius
		var base: Dictionary = war.logistics.place(side, at)
		if not base.is_empty():
			base.force = bot.force
			ai_put[side] += 1
			bot.bases += 1
			return true
	return false
