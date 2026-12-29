extends "res://scripts/logistics/front_reserve.gd"

const UNIT := preload("res://scripts/logistics/campaign_unit.gd")

# Deploy only this army's recruits. The native side-wide dispatch otherwise
# puts every BOT's reinforcements in the same convoy, regardless of objective.
func _ai_deploy_own(side: int) -> void:
	var commander = war.commanders[side]
	if not "armies" in commander:
		super._ai_deploy_own(side)
		return
	var pending := 0
	for row in held[side]:
		if commander.armies.has(row.force):
			pending |= 1 << int(row.force)
	if pending == 0:
		return
	var previous: int = UNIT.ordering_force
	var home: Vector2 = war.front.depots[side]
	var direction := 1.0 if side == 0 else -1.0
	for force in commander.armies:
		if (pending & (1 << int(force))) == 0:
			continue
		var bot = commander.armies[force]
		var at: Vector2 = bot.target.move_toward(home, minf(AI_SHORT, bot.target.distance_to(home) * 0.6))
		for i in 8:
			if war.rule_at(at) * direction > 0.1:
				break
			at = at.lerp(home, 0.25)
		UNIT.ordering_force = force
		if war.order(side, "deploy", {"at": at}) == "":
			bot.orders += 1
	UNIT.ordering_force = previous
