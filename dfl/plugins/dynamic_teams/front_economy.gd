extends "res://scripts/logistics/campaign_economy.gd"

const UNIT := preload("res://scripts/logistics/campaign_unit.gd")
const SUPPLY := preload("res://scripts/logistics/supply_net.gd")
var shares := [1.0, 1.0]
var managed := [false, false]
var deliveries: WeakRef
var training_lines := [LINES, LINES]
var extra_by_force := [PackedFloat32Array(), PackedFloat32Array()]
var _count_frame := -1

func purses(side: int) -> int:
	return UNIT.forces_of(side)

# The stock belongs to the whole side. Keep the larger side's normal budget.
func open_more(front: bool) -> void:
	var largest := maxi(purses(0), purses(1))
	for side in 2:
		var n := purses(side)
		if front and n > LINES:
			training_lines[side] = n
			extra_by_force[side].resize(n)
		if front and n < largest:
			shares[side] = float(n) / largest
			for res in ["supply", "manpower"]:
				stock[side][res] *= shares[side]
		if n > fstock[side].size():
			fstock[side].resize(n)
	_split_now()

# Advance only the jobs active at the start of the tick. Let the game finish
# each expired job, including reserve, rider and rally handling, without
# giving the next waiting job a second tick.
func _train(side: int, dt: float) -> void:
	var jobs: Array = queue[side]
	if training_lines[side] == LINES or jobs.size() <= LINES:
		super._train(side, dt)
		return
	var active := mini(jobs.size(), training_lines[side])
	var i := 0
	while i < active:
		var job: Dictionary = jobs[i]
		job.left -= dt
		if job.left > 0.0:
			i += 1
			continue
		if i >= LINES:
			jobs.remove_at(i)
			jobs.push_front(job)
		super._train(side, 0.0)
		active -= 1

# FrontCap stores only three seats per side. For later seats the native
# held() adds the entire side's extra population instead of the seat's.
func held(side: int, force := -1) -> float:
	var total := super.held(side, force)
	if not count_all or room_off or extra_by_force[side].is_empty():
		return total
	# FrontCap.recount queries the side total on the main thread. Never
	# access live nodes from the campaign worker.
	if OS.get_thread_caller_id() == OS.get_main_thread_id() and _count_frame != Engine.get_process_frames():
		_count_frame = Engine.get_process_frames()
		_count_extra()
	if force < 3:
		return total
	return total - extra_n[side * 4] + extra_by_force[side][force]

func _count_extra() -> void:
	var game = ArmyCap._the_game()
	if game == null:
		return
	for counts in extra_by_force:
		counts.fill(0.0)
	for s in game.soldiers:
		if not is_instance_valid(s) or s.dead or s.cuffed or s.team not in [0, 1]:
			continue
		if s.has_meta(&"campaign_unit"):
			var unit = war.unit(int(s.get_meta(&"campaign_unit")))
			if unit != null and not unit.empty():
				if not ArmyCap.old and s.downed and unit.force >= 3 and not HqGuard.holds(unit):
					extra_by_force[s.team][unit.force] -= 1.0
				continue
		if s.force < 3 or (not ArmyCap.old and (s.downed or (s.cls != null and s.cls.kind in [SoldierClass.Kind.CREW, SoldierClass.Kind.PORTER]))):
			continue
		extra_by_force[s.team][s.force] += 1.0
	for post in Outpost.live:
		if not is_instance_valid(post) or post.ruin or post.team not in [0, 1] or post.runners == null or not is_instance_valid(post.fob) or post.fob.force < 3:
			continue
		var runners = post.runners
		var owed := int(runners.get("_owed"))
		if runners.medics != null:
			owed += int(runners.medics.get("_owed"))
		if runners.garrison != null:
			var pending: Array = runners.garrison.get("_owed")
			for role in pending.size():
				owed += int(pending[role]) * int(runners.garrison.men_cost(role))
		extra_by_force[post.team][post.fob.force] += owed
	if is_instance_valid(game.supply):
		for facility in game.supply.facilities:
			if not is_instance_valid(facility) or facility.hp <= 0.0 or facility.team not in [0, 1] or facility.force < 3:
				continue
			for order_id in facility.queue:
				extra_by_force[facility.team][facility.force] += MenCap.soldiers_of(facility.kind, order_id)

func earn(side: int, res: String, n: float, force := -1) -> void:
	if n > 0.0 and (force < 0 or not SUPPLY.fob_owner_on) and res in ["supply", "manpower"]:
		n *= shares[side]
	super.earn(side, res, n, force)

func cap_of(side: int, force := -1) -> int:
	var cap := super.cap_of(side, mini(force, 2) if fixed_room else force)
	if room_off or not fixed_room or shares[side] == 1.0:
		return cap
	return floori(cap * shares[side])

# Native FrontBuy otherwise issues a second, team-funded order after the bot's own.
func order(side: int, kind: String, args: Dictionary) -> Variant:
	if kind == "train" and managed[side] and (UNIT.ordering_force < 0 or FRONT_BOTS.general):
		return "Training is handled by individual armies."
	return super.order(side, kind, args)

func publish(snap: Dictionary) -> void:
	super.publish(snap)
	var supply = deliveries.get_ref() if deliveries != null else null
	for side in 2:
		if shares[side] == 1.0:
			continue
		var row: Dictionary = snap.economy[side]
		row.expect.supply *= shares[side]
		row.expect.men *= shares[side]
		row.expect.ground *= shares[side]
		if not row.lorries or supply == null:
			continue
		var diff: Vector2 = supply.shared_rate(side) * (1.0 - shares[side])
		row.income.supply = roundf(lorry_income[side].x - diff.x)
		row.income.men = snappedf(lorry_income[side].y - diff.y, 0.1)
		for f in row.forces.size():
			if f < lorry_income_f[side].size():
				var rate: Vector2 = lorry_income_f[side][f] - diff / purses(side)
				row.forces[f].income.supply = roundf(rate.x)
				row.forces[f].income.men = snappedf(rate.y, 0.1)
