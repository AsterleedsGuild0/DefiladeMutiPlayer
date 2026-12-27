extends RefCounted

static var real
static var loader
static var supply_path: String

static func enabled() -> bool:
	return real.enabled()

static func wanted(g) -> bool:
	return real.wanted(g)

static func intro_at(g, at: Vector3) -> Vector3:
	return real.intro_at(g, at)

static func stand(g, team: int, force: int) -> Vector3:
	return real.stand(g, team, force)

static func forward(g, team: int) -> Vector3:
	return real.forward(g, team)

static func lay(g) -> void:
	var first_vehicle: int = g.vehicles.size()
	real.lay(g)
	var session = load("res://scripts/core/net.gd").get("session")
	if session == null or session.side_forces.size() < 2 or session.side_forces.max() <= 3 or g.campaign != null:
		return
	var net = g.supply
	var roster: Array = [session.side_forces[0], session.side_forces[1]]
	if net.fobs.size() >= roster[0] + roster[1]:
		return
	# AI HQs may have force -1. Their initial diggers retain the army IDs.
	var present := [{}, {}]
	for i in range(first_vehicle, g.vehicles.size()):
		var v = g.vehicles[i]
		if v.team in [0, 1]:
			present[v.team][v.force] = true
	loader.say("dynamic_teams", "Opening: %d HQs before retries" % net.fobs.size())
	if not loader.refit(net, load(supply_path)):
		return
	for side in 2:
		var count := 0
		for base in net.fobs:
			if base.team == side:
				count += 1
		if count != present[side].size():
			continue
		for army in roster[side]:
			if not present[side].has(army):
				_retry(g, net, side, army, roster[side])
				net.opening_gap = 0.0

static func _retry(g, net, side: int, army: int, total: int) -> void:
	var before: int = net.fobs.size()
	var normal: float = net.own_spacing()
	for gap in [normal, 160.0, 140.0, 120.0]:
		if gap > normal:
			continue
		net.opening_gap = gap
		# Vary the width used to obtain a search origin, never the army ID.
		for width in [total, total + 1, total + 3]:
			if width > 63:
				continue
			real._raise_one(g, net, side, army, width)
			if net.fobs.size() > before:
				loader.say("dynamic_teams", "Restored HQ %d/%d at %d m spacing" % [side, army, gap])
				return
