extends "res://scripts/core/mp_split.gd"
## The host window forwards joiners to the battle process.

const GAME_MOST := 7
var joiner_limit := GAME_MOST

func _on_outer_in(id: int) -> void:
	if _links.size() < GAME_MOST or _links.size() >= joiner_limit:
		super._on_outer_in(id)
		return
	# The game counts the links it has: it gets to see none, and the new one is put with the others afterwards.
	var had: Dictionary = _links
	_links = {}
	super._on_outer_in(id)
	had.merge(_links)
	_links = had
