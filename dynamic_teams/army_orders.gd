extends "res://scripts/core/net_command.gd"

const SUPPLY := preload("res://scripts/logistics/supply_net.gd")
const NETWORK := preload("res://scripts/core/net.gd")
const RTS := preload("res://scripts/logistics/rts_seat.gd")
var _army := -1

# NetCommand checks arguments before switching the command layer to the peer.
# SupplyNet also consults ordering_force before it consults that layer.
func _host_call(from: int, d) -> void:
	var session = NETWORK.session
	if session == null or session.side_forces.size() != 2 or session.side_forces.max() <= 3 or not session.clients.has(from):
		super._host_call(from, d)
		return
	var peer: Dictionary = session.clients[from]
	var side := int(peer.get("team", -1))
	if side < 0 or side > 1 or session.side_forces[side] <= 1:
		super._host_call(from, d)
		return
	var army := int(peer.get("force", -1))
	if army < 0 or army >= session.side_forces[side]:
		return
	var previous := _army
	var ordering: int = SUPPLY.ordering_force
	_army = army
	SUPPLY.ordering_force = army
	super._host_call(from, d)
	SUPPLY.ordering_force = ordering
	_army = previous

# Check only the actor, not targets such as an ally being repaired.
func _args_ok(fn: String, a: Array, team: int) -> bool:
	if not super._args_ok(fn, a, team):
		return false
	if _army < 0:
		return true
	match fn:
		"detach_hull", "land_hull", "set_digger_auto", "_gear_order", "_load", "_unload", "_grad_click", "@deploy", "_commit_tos_plan", "@radar_rally":
			return _owned(a[0])
		"disband_squad", "dismount_squad", "mount_squad", "set_formation", "set_standing", "set_assault_play", "set_retreat", "make_leader", "set_ammo_orders":
			var owner: int = RTS.seat_of(a[0])
			return owner < 0 or owner == _army
		"train_medevac", "train_ambulance", "_post_buy_runner", "_post_buy_medevacs", "_post_train", "_fob_buy_digger", "@rally", "cancel_site", "pull_down":
			return _owned(a[0])
	return true

func _owned(obj) -> bool:
	if obj == null:
		return true
	var owner = obj.get("force")
	return owner == null or owner < 0 or owner == _army

func _apply_state(cl, st: Dictionary, from: int) -> String:
	var why := super._apply_state(cl, st, from)
	if why != "" or _army < 0:
		return why
	# The client sends the entire selection with every order. Discard stale
	# references individually, not the valid actors in the same command.
	_keep_owned(cl.selected_vehicles)
	_keep_owned(cl._dropping)
	for i in range(cl.net_held.size() - 1, -1, -1):
		if not cl._mine(cl.net_held[i]):
			cl.net_held.remove_at(i)
	if not _owned(cl.selected_fob):
		cl.selected_fob = null
	if not _owned(cl.selected_facility):
		cl.selected_facility = null
	if not _owned(cl._op_base):
		cl._op_base = null
	return ""

func _keep_owned(vehicles: Array) -> void:
	for i in range(vehicles.size() - 1, -1, -1):
		if not _owned(vehicles[i]):
			vehicles.remove_at(i)
