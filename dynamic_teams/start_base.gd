extends RefCounted

static func repair(g, roster: Array, loader) -> void:
	var net = g.supply
	var supply_path: String = loader.dir_of("dynamic_teams").path_join("opening_supply.gd")
	# AI HQs may have force -1. Their initial diggers retain the army IDs.
	var present := [{}, {}]
	for v in g.vehicles:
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
				_retry(g, net, side, army, roster[side], loader)
				net.opening_gap = 0.0

static func _retry(g, net, side: int, army: int, total: int, loader) -> void:
	var real = load("res://scripts/logistics/start_base.gd")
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
