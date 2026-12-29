extends "res://scripts/core/net.gd"
## The host's window also occupies a connection in the battle process.

func host(port = null, upnp = null, stun = null):
	var slots := OS.get_environment("DYNAMIC_TEAM_SLOTS").to_int()
	if slots > 8 and slots <= load("res://scripts/core/match_seats.gd").MOST_PLAYERS:
		max_peers = maxi(max_peers, slots)
	return super.host(port, upnp, stun)
