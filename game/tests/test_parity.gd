extends "res://tests/base_test.gd"
## Replays the Python run goldens (ARCHITECTURE §9) and compares state_hash every 10 ticks, the
## event results, the outcome and the final Newick. On the first hash mismatch it writes
## user://parity_fail_<seed>_<tick>.json for tools/diff_state.py.

const Params := preload("res://sim/params.gd")
const Sim := preload("res://sim/sim.gd")
const GOLDEN := "res://tests/golden/"


func _golden(name: String) -> Dictionary:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN + name))
	check(doc is Dictionary, "missing golden %s; run make golden" % name)
	return doc if doc is Dictionary else {}


func _replay(seed_value: int) -> void:
	var g := _golden("run_%d.json" % seed_value)
	if g.is_empty():
		return
	var params: RefCounted = Params.load_file(GOLDEN + String(g["params"]))
	var sim: Sim = Sim.new(params, seed_value)
	for evt: Dictionary in g["events"]:
		sim.schedule_event(evt.duplicate(true))
	var expected: Dictionary = {}
	for pair: Array in g["hashes"]:
		expected[int(pair[0])] = String(pair[1])
	var checked := 0
	var mismatch := -1
	if not _check_hash(sim, expected, seed_value):
		return
	checked += 1
	while sim.outcome == 0:
		sim.step()
		if expected.has(sim.tick):
			if not _check_hash(sim, expected, seed_value):
				mismatch = sim.tick
				break
			checked += 1
	if mismatch >= 0:
		return
	check_eq(checked, expected.size(), "seed %d hash checkpoints" % seed_value)
	check_eq(sim.tick, int(g["final_tick"]), "seed %d final tick" % seed_value)
	check_eq(sim.outcome_name(), String(g["outcome"]), "seed %d outcome" % seed_value)
	check_eq(sim.luca_node, int(g["luca_node"]), "seed %d luca_node" % seed_value)
	var results: Array = g["results"]
	check_eq(sim.event_log.size(), results.size(), "seed %d event count" % seed_value)
	for i in mini(sim.event_log.size(), results.size()):
		check_eq([sim.event_log[i]["accepted"], sim.event_log[i]["reason"]],
				[bool(results[i][0]), String(results[i][1])], "seed %d event %d" % [seed_value, i])
	check_eq(sim.export_newick(), String(g["newick"]), "seed %d newick" % seed_value)
	check_eq(sim.state_hash(), String(g["final_hash"]), "seed %d hash after export" % seed_value)


func _check_hash(sim: Sim, expected: Dictionary, seed_value: int) -> bool:
	var got := sim.state_hash()
	if got == expected[sim.tick]:
		return true
	var path := "user://parity_fail_%d_%d.json" % [seed_value, sim.tick]
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(sim.dump_state()))
	f.close()
	check(false, "seed %d: state_hash differs at tick %d; dump at %s" % [seed_value, sim.tick,
			ProjectSettings.globalize_path(path)])
	return false


func test_parity_seed_1() -> void:
	_replay(1)


func test_parity_seed_2() -> void:
	_replay(2)


func test_parity_seed_3() -> void:
	_replay(3)
