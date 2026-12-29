extends "res://scripts/logistics/supply_net.gd"

var shares := [1.0, 1.0]

# FrontLorrySupply pays for elapsed haul time, then stamps the actual arrival.
# Scale that time only for shared deliveries, before caps, receipts and credits.
func _deliver(f: Fob) -> void:
	var team: int = f.team
	if not campaign_rules() or shares[team] == 1.0 or not FRONT_LORRY.applies(self) or FRONT_LORRY._owner(self, f) >= 0:
		super._deliver(f)
		return
	var k: float = shares[team]
	var now: float = FRONT_LORRY.clock
	var trip: float = FRONT_LORRY.run_time(self, f)
	var elapsed := clampf(now - float(f.get_meta(&"front_paid_at", now - trip)), 0.0, trip)
	# Round the original truckload, not each side's share (450 / 4 is 112.5).
	var nominal := roundf(FRONT_LORRY.rate(self, f).x * (elapsed / 60.0))
	var exact := minf(nominal * k, FRONT_LORRY._supply_room(self, team))
	f.set_meta(&"front_paid_at", now - elapsed * k)
	var delta: float = exact - FRONT_LORRY.deliver(self, f)
	if delta != 0.0:
		credit(team, delta, SIDE)
		earned[team] = earned_total(team) + delta
		FRONT_LORRY.paid[team] += delta
		var receipt: Vector3 = f.get_meta(&"front_pay")
		receipt.x = exact
		f.set_meta(&"front_pay", receipt)
	delivered.emit(f, exact)

func shared_rate(side: int) -> Vector2:
	var rate := Vector2.ZERO
	for f in fobs:
		if not is_instance_valid(f) or f.team != side or not f.built or f.hp <= 0.0 or f.post:
			continue
		if FRONT_LORRY._owner(self, f) < 0 and is_live(f) and not own_lorry_lost(f):
			rate += FRONT_LORRY.rate(self, f)
	return rate
