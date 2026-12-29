extends "res://scripts/ai/campaign_commander.gd"

const UNIT := preload("res://scripts/logistics/campaign_unit.gd")
const BOOK := preload("res://scripts/modes/campaign_book.gd")
const ZONES := preload("res://scripts/logistics/front_zones.gd")
const LOGISTICS := preload("res://scripts/logistics/campaign_logistics.gd")
const K := UNIT.Kind
const LINE := [K.RIFLES, K.AT, K.MG, K.RECON, K.MORTAR, K.IFV, K.TANKS]

# Regional generals still describe map sectors. Each occupied AI seat gets a
# separate objective, force composition and budget, not another map sector.
class BotArmy:
	var force: int
	var objective := -1
	var target: Vector2
	var troops := []
	var counts := {}
	var recruited := 0
	var bases := 0
	var orders := 0

	func _init(f: int, destination: Vector2) -> void:
		force = f
		target = destination

var armies := {}

func assign_bots(mask: int, total: int) -> void:
	for f in total:
		if mask & (1 << f):
			armies[f] = BotArmy.new(f, war.front.depots[1 - side])

func think() -> void:
	if not war.ai_buys(side):
		return
	var eco = war.system("economy")
	var zones = ZONES.of(war)
	for f in armies:
		armies[f].counts.clear()
	for u in war.units:
		if u.side != side or not armies.has(u.force) or u.empty():
			continue
		var bot: BotArmy = armies[u.force]
		bot.troops.append(u)
		bot.counts[u.kind] = bot.counts.get(u.kind, 0) + 1
	var previous: int = UNIT.ordering_force
	for f in armies:
		var bot: BotArmy = armies[f]
		UNIT.ordering_force = bot.force
		_recruit(bot, eco)
		_direct(bot, zones)
		bot.troops.clear()
	UNIT.ordering_force = previous

func _recruit(bot: BotArmy, eco) -> void:
	for job in eco.queue[side]:
		if job.force == bot.force:
			return
	var supply: float = eco.amount(side, "supply", bot.force)
	var available := supply - building_budget(bot.force)
	var book = BOOK.i()
	var best := -1
	var score := -INF
	for role in LINE:
		var priority: float = _share(role) / (1.0 + bot.counts.get(role, 0))
		if role == K.RIFLES and not bot.counts.has(role):
			priority = 1.0
		elif role == LINE[1 + bot.force % (LINE.size() - 1)]:
			priority *= 2.0
		if priority <= score:
			continue
		var di := _buy_def(role)
		if di < 0:
			continue
		var d: Dictionary = book.unit(di)
		if not d.has("cost") or not BOOK.side_may(d, side) or not eco.in_war(war, d):
			continue
		# A delayed build must not prevent the army replacing its last squad.
		if available < d.cost.get("supply", 0.0) and not (role == K.RIFLES and not bot.counts.has(role)):
			continue
		if eco.can_pay(side, d.cost, bot.force) and eco.room(side, d, bot.force):
			best = di
			score = priority
	if best >= 0 and war.order(side, "train", {"def": book.unit(best).id}) == "":
		bot.recruited += 1

# Only start a site if the army can still afford an infantry squad.
func can_build(force: int, supply: float, cost: float) -> bool:
	if supply < cost or building_budget(force) > 0.0:
		return false
	var di := _buy_def(K.RIFLES)
	return di >= 0 and supply >= cost + BOOK.i().unit(di).cost.get("supply", 0.0)

# Convoys are paid on departure, not when the site is chosen. Don't spend
# the next shipment's money on recruits while the first truck is en route.
func building_budget(force: int) -> float:
	var budget := 0.0
	for base in war.fobs:
		if base.side != side or base.get("force", -1) != force or base.built >= 1.0:
			continue
		var due: float = LOGISTICS.BUILD_LOAD - base.delivered
		for truck in war.convoys:
			if truck.to == base.id:
				due -= truck.load
		budget += maxf(0.0, ceilf(due / LOGISTICS.LOAD)) * LOGISTICS.RUN_PRICE
	return budget

func _direct(bot: BotArmy, zones) -> void:
	if zones != null and not zones.zones.is_empty():
		var n: int = zones.zones.size()
		if bot.objective < 0 or zones.hold[bot.objective].holder == side:
			for j in n:
				var index: int = (bot.force + j) % n
				if zones.hold[index].holder != side:
					bot.objective = index
					break
		if bot.objective >= 0:
			bot.target = zones.zones[bot.objective].pos
	for u in bot.troops:
		# Leave special missions, construction crews and player orders intact.
		if u.kind not in LINE or u.op != 0 or u.players() or u.broken or u.ride != "" or not u.can_attack():
			continue
		if u.goal != Vector2.INF or u.pos.distance_to(bot.target) < 45.0:
			continue
		if war.order(side, "attack", {"unit": u.id, "at": bot.target}) == "":
			bot.orders += 1
