extends RefCounted
## Save files (ARCHITECTURE §6): the event log as JSON plus a `.hash` sidecar holding the tick and
## state_hash at save time. Loading replays the log; the sidecar proves the replay reached the same
## state. Files live in user://saves/ as <YYYY-MM-DD_HH-MM-SS>_seed<seed>_t<tick>.json.

const DIR := "user://saves"


## Write the save and its sidecar. Returns the .json path.
static func save(session: RefCounted, dir: String = DIR) -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var base := "%s/%s_seed%d_t%d" % [dir, stamp, session.run_seed, session.sim.tick]
	var doc: Dictionary = session.save_log()
	doc["tick"] = session.sim.tick
	var f := FileAccess.open(base + ".json", FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, " ") + "\n")
	f.close()
	f = FileAccess.open(base + ".hash", FileAccess.WRITE)
	f.store_string("%d %s\n" % [session.sim.tick, session.sim.state_hash()])
	f.close()
	return base + ".json"


static func read(path: String) -> Dictionary:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return doc if doc is Dictionary else {}


## [tick, hash] from the sidecar, or [-1, ""] if it is missing or malformed.
static func read_hash(path: String) -> Array:
	var hp := path.get_basename() + ".hash"
	if not FileAccess.file_exists(hp):
		return [-1, ""]
	var parts := FileAccess.get_file_as_string(hp).strip_edges().split(" ")
	if parts.size() != 2 or not parts[0].is_valid_int():
		return [-1, ""]
	return [int(parts[0]), parts[1]]


## Saves in `dir`, newest first: [{path, name, seed, tick, map, mutators}].
static func list(dir: String = DIR) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var files := DirAccess.get_files_at(dir)
	var names := PackedStringArray()
	for f in files:
		if f.ends_with(".json"):
			names.append(f)
	names.sort()
	names.reverse()  # the timestamp prefix sorts chronologically
	for n in names:
		var path := dir + "/" + n
		var doc := read(path)
		if doc.is_empty():
			continue
		out.append({"path": path, "name": n.get_basename(), "seed": int(doc.get("seed", 0)),
				"tick": int(doc.get("tick", -1)), "map": String(doc.get("map", "default")),
				"mutators": Array(doc.get("mutators", []))})
	return out
