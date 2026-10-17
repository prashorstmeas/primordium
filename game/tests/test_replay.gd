extends "res://tests/base_test.gd"
## M5: a scripted UI-free session is run, saved, replayed from the log, and must reach the same
## final state_hash (ARCHITECTURE §6). Uses the small golden world for speed.

const Session := preload("res://ui/session.gd")
const Sim := preload("res://sim/sim.gd")
const SMALL := "res://tests/golden/params_small.compiled.json"
const END := 300


static func scripted(s: Session) -> void:
	while s.sim.tick < END and s.sim.outcome == 0:
		var ids: PackedInt64Array = s.sim.cells.cell_id
		match s.sim.tick:
			15: s.issue({"type": "SHELTER", "cell_ids": Array(ids.slice(0, 6))})
			16: s.issue({"type": "SHELTER", "cell_ids": [ids[0]]})  # rejected: cooldown
			35: s.issue({"type": "RELOCATE", "cell_ids": Array(ids.slice(0, 5)), "x": 12, "y": 13})
			70: s.issue({"type": "STRESS", "x": 7, "y": 12})
			90: s.issue({"type": "NAME_CLADE", "cell_ids": [ids[0]], "name": "Replay test"})
		s.step()


func test_replay_matches_saved_run() -> void:
	var a := Session.new(4, [], false, SMALL)
	scripted(a)
	var accepted := 0
	for e: Dictionary in a.sim.event_log:
		if e["accepted"]:
			accepted += 1
	check_eq(a.sim.event_log.size(), 5, "events issued")
	check_eq(accepted, 4, "events accepted")
	# Through JSON text, as a save file would be (numbers come back as floats).
	var doc: Dictionary = JSON.parse_string(JSON.stringify(a.save_log()))
	var b: RefCounted = Session.replay(doc, a.sim.tick, SMALL)
	check_eq(b.sim.tick, a.sim.tick, "replayed tick")
	check_eq(b.sim.state_hash(), a.sim.state_hash(), "replayed state_hash")
	check_eq(b.log_events.size(), a.log_events.size(), "replayed log size")
	# The events must actually have changed the run: a plain run differs.
	var plain := Sim.new(a.params, 4)
	plain.run(a.sim.tick)
	check(plain.state_hash() != a.sim.state_hash(), "events had no effect on the state")


func test_replay_to_mid_tick() -> void:
	var a := Session.new(5, [], false, SMALL)
	scripted(a)
	var doc: Dictionary = JSON.parse_string(JSON.stringify(a.save_log()))
	var mid: RefCounted = Session.replay(doc, 50, SMALL)
	var ref := Session.new(5, [], false, SMALL)
	while ref.sim.tick < 50:
		var ids: PackedInt64Array = ref.sim.cells.cell_id
		if ref.sim.tick == 15:
			ref.issue({"type": "SHELTER", "cell_ids": Array(ids.slice(0, 6))})
		elif ref.sim.tick == 16:
			ref.issue({"type": "SHELTER", "cell_ids": [ids[0]]})
		elif ref.sim.tick == 35:
			ref.issue({"type": "RELOCATE", "cell_ids": Array(ids.slice(0, 5)), "x": 12, "y": 13})
		ref.step()
	check_eq(mid.sim.tick, 50, "stopped at tick")
	check_eq(mid.sim.state_hash(), ref.sim.state_hash(), "mid-run state_hash")
