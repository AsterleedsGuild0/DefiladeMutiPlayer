extends "res://scripts/logistics/campaign_economy.gd"

const UNIT := preload("res://scripts/logistics/campaign_unit.gd")
const SUPPLY := preload("res://scripts/logistics/supply_net.gd")
var shares := [1.0, 1.0]
var managed := [false, false]
var deliveries: WeakRef

func purses(side: int) -> int:
	return UNIT.forces_of(side)

# The stock belongs to the whole side. Keep the larger side's normal budget.
func open_more(front: bool) -> void:
	var largest := maxi(purses(0), purses(1))
	for side in 2:
		var n := purses(side)
		if front and n < largest:
			shares[side] = float(n) / largest
			for res in ["supply", "manpower"]:
				stock[side][res] *= shares[side]
		if n > fstock[side].size():
			fstock[side].resize(n)
	_split_now()

func earn(side: int, res: String, n: float, force := -1) -> void:
	if n > 0.0 and (force < 0 or not SUPPLY.fob_owner_on) and res in ["supply", "manpower"]:
		n *= shares[side]
	super.earn(side, res, n, force)

func cap_of(side: int, force := -1) -> int:
	var cap := super.cap_of(side, mini(force, 2))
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
