extends RefCounted

# Only attributed battle facts cross machines. In particular never forward a raw
# roster, coordinates, observation snapshots, hit hints, or native peer objects.
const EVENTS := ["begin", "occupancy", "aar_down", "aar_hull", "vehicle_loss", "soldier_death", "soldier_recovered", "end"]
const CREDITS := ["native", "unknown", "preexisting", "unresolved_record", "conflicting_record", "friendly"]

static func _number(n) -> bool:
	return (n is int or n is float) and is_finite(n) and n >= -1 and n <= 2147483647

static func _int_field(n) -> bool:
	return _number(n) and int(n) == n

static func _ids(from: Dictionary, to: Dictionary, fields: Array) -> bool:
	for key in fields:
		if not _int_field(from.get(key)):
			return false
		to[key] = int(from[key])
	return true

static func _actor(data) -> Dictionary:
	var actor := {}
	if not data is Dictionary or not _ids(data, actor, ["unit", "team", "force", "kind"]):
		return {}
	if data.get("category") not in ["soldier", "vehicle"] or actor.unit <= 0:
		return {}
	actor.category = data.category
	actor.affiliation = "ai" if data.get("affiliation") == "ai" else "unknown"
	if _int_field(data.get("record")):
		actor.record = int(data.record)
	return actor

static func _begin(raw: Dictionary, row: Dictionary) -> bool:
	var start = raw.get("started")
	if raw.get("role") != "host" or raw.get("schema") != 2 or not start is String or start.length() != 19:
		return false
	for i in start.length():
		if start[i] not in "0123456789-T:":
			return false
	row.merge({"role":"host", "schema":2, "started":start, "sides":[]})
	return _layout(raw, row)

static func _layout(raw: Dictionary, row: Dictionary) -> bool:
	var sides = raw.get("sides", [])
	if sides == null:
		return true
	if not sides is Array or sides.size() > 32:
		return false
	for side in sides:
		if not side is Dictionary or not _int_field(side.get("forces")) or side.forces < 0 or side.forces > 63:
			return false
		var clean := {"forces":int(side.forces)}
		if side.has("ai_slots"):
			if not side.ai_slots is Array or side.ai_slots.size() > side.forces:
				return false
			clean.ai_slots = []
			for slot in side.ai_slots:
				if not _int_field(slot) or slot < 0 or slot >= side.forces:
					return false
				clean.ai_slots.append(int(slot))
		if side.has("player_slots"):
			if not side.player_slots is Array or side.player_slots.size() > 128:
				return false
			clean.player_slots = []
			for slot in side.player_slots:
				if not _int_field(slot) or slot < 0 or slot >= side.forces:
					return false
				clean.player_slots.append(int(slot))
		row.sides.append(clean)
	return true

static func project(raw: Dictionary) -> Dictionary:
	if raw.get("event") not in EVENTS or not _number(raw.get("sim_time")):
		return {}
	var row := {"event":raw.event, "sim_time":raw.sim_time}
	match raw.event:
		"begin":
			if not _begin(raw, row):
				return {}
		"occupancy":
			row.sides = []
			if not _layout(raw, row) or row.sides.is_empty():
				return {}
		"end":
			row.reason = "ended" if raw.get("reason") == "ended" else "interrupted"
		"aar_hull", "aar_down":
			if not _ids(raw, row, ["epoch", "index", "source_record", "source_team", "victim_team", "victim_kind"]) or raw.get("attribution") not in CREDITS:
				return {}
			row.attribution = raw.attribution
			if _number(raw.get("native_time")):
				row.native_time = raw.native_time
			for field in ["source_role", "victim_record"]:
				if _int_field(raw.get(field)):
					row[field] = int(raw[field])
			for key in ["source", "victim"]:
				if raw.has(key):
					row[key] = _actor(raw[key])
					if row[key].is_empty():
						return {}
		_:
			row.victim = _actor(raw.get("victim"))
			if row.victim.is_empty() or row.victim.unit != raw.get("unit"):
				return {}
			row.unit = row.victim.unit
			if raw.event != "vehicle_loss":
				row.was_downed = raw.get("was_downed") == true
			var prev = raw.get("preceding_down")
			if raw.event == "soldier_death" and prev is Dictionary:
				var ref := {"source":_actor(prev.get("source"))}
				if ref.source.is_empty() or not _ids(prev, ref, ["epoch", "index"]):
					return {}
				row.preceding_down = ref
	return row
