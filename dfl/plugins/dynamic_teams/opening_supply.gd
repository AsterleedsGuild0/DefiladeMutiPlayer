extends "res://scripts/logistics/supply_net.gd"

# Only set while StartBase retries a missing army, never for player orders.
var opening_gap := 0.0

func own_spacing() -> float:
	return opening_gap if opening_gap > 0.0 else super.own_spacing()
