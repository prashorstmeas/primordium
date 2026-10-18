extends "res://tests/base_test.gd"
## M5 run variety (MVP_SPEC §12): bet payouts, the "History without you" twin, mutator replay.

const Session := preload("res://ui/session.gd")
const Sim := preload("res://sim/sim.gd")
const SMALL := "res://tests/golden/params_small.compiled.json"


## Independent share: walk every living cell's ancestry to the root.
static func naive_share(sim: Sim, node: int) -> float:
	var n := sim.cells.size()
	if n == 0:
		return 0.0
	var hits := 0
	for k in n:
		var x: int = sim.cells.node[k]
		while x != -1:
			if x == node:
				hits += 1
				break
			x = sim.phylo.parent_of(x)
	return float(hits) / float(n)


func test_bet_payout_matches_hand_check() -> void:
	var s := Session.new(1, [], false, SMALL)
	s.run_until(40)
	var first: int = s.sim.cells.cell_id[0]
	var all_ids := Array(s.sim.cells.cell_id)
	s.issue({"type": "NAME_CLADE", "cell_ids": [first], "name": "One cell"})
	s.step()
	s.issue({"type": "NAME_CLADE", "cell_ids": all_ids, "name": "Everyone"})
	s.issue({"type": "NAME_CLADE", "cell_ids": [999999], "name": "Ghost"})  # rejected: no bet
	s.step()
	check_eq(s.bets.size(), 2, "accepted bets")
	s.run_until(400)
	var results := s.bet_results()
	check_eq(results.size(), 2, "bet rows")
	for r in results:
		var share_now := naive_share(s.sim, int(r["node"]))
		check(absf(float(r["final_share"]) - share_now) == 0.0, "final share for %s" % r["name"])
		var expect := roundi(100.0 * (1.0 - float(r["share"]))) if share_now >= 0.5 else 0
		check_eq(int(r["payout"]), expect, "payout for %s" % r["name"])
	# "One cell" was named at 1 of the 40-tick population; "Everyone" can't win anything.
	check(float(results[0]["share"]) > 0.0 and float(results[0]["share"]) < 0.2, "small clade share")
	check_eq(int(results[1]["payout"]), 0, "naming everyone pays nothing")


func test_twin_equals_fresh_no_event_run() -> void:
	var s := Session.new(2, [], true, SMALL)
	while s.sim.tick < 250 and s.sim.outcome == 0:
		if s.sim.tick == 20:
			s.issue({"type": "SHELTER", "cell_ids": Array(s.sim.cells.cell_id.slice(0, 10))})
		if s.sim.tick == 60:
			s.issue({"type": "STRESS", "x": 8, "y": 12})
		s.step()
	s.finish_twin()
	check(s.poll_twin(), "twin finished")
	var fresh := Sim.new(s.params, 2)
	fresh.run(s.sim.tick)
	check_eq(s.twin.tick, s.sim.tick, "twin stopped at the main run's tick")
	check_eq(s.twin.state_hash(), fresh.state_hash(), "twin state_hash")
	check(s.twin.state_hash() != s.sim.state_hash(), "player events changed the main run")
	check(s.twin_summary() != null, "twin summary available")


## M8: without threads (Web) the twin runs inline. It must end exactly like the threaded twin,
## and it must never step past the main run's tick.
func test_inline_twin_matches_threaded_twin() -> void:
	var was := Session.inline_twin
	var ends: Array[Dictionary] = []
	for inline in [false, true]:
		Session.inline_twin = inline
		var s := Session.new(2, [], true, SMALL)
		check_eq(s.twin_is_inline(), inline, "twin mode")
		var ahead := false
		while s.sim.tick < 250 and s.sim.outcome == 0:
			if s.sim.tick == 20:
				s.issue({"type": "SHELTER", "cell_ids": Array(s.sim.cells.cell_id.slice(0, 10))})
			s.step()
			if inline and s.sim.tick % 7 == 0:
				s.step_twin(1 << 30)
				ahead = ahead or s.twin.tick > s.sim.tick
				check_eq(s.twin.tick, s.sim.tick, "inline twin caught up at tick %d" % s.sim.tick)
		check(not ahead, "inline twin never ahead of the main run")
		if inline:
			check(s.twin_summary() == null, "no twin summary while the inline twin is live")
		s.finish_twin()
		check(s.poll_twin(), "twin finished")
		check(not s.twin_is_inline(), "inline twin retired")
		ends.append(s.twin_summary())
	Session.inline_twin = was
	check_eq(ends[1]["state_hash"], ends[0]["state_hash"], "inline and threaded twins end with the same hash")
	check_eq(ends[1]["outcome"], ends[0]["outcome"], "same outcome")
	check_eq(ends[1]["end_tick"], ends[0]["end_tick"], "same end tick")
	var fresh := Sim.new(Session.new(2, [], false, SMALL).params, 2)
	fresh.run(int(ends[1]["end_tick"]))
	check_eq(ends[1]["state_hash"], fresh.state_hash(), "inline twin equals a fresh no-event run")


## M8: the Web build downloads an export as one .zip; every file must round-trip unchanged.
func test_export_zip_round_trip() -> void:
	var s := Session.new(1, [], false, SMALL)
	s.run_until(60)
	var dir := s.export("user://test_zip_export")
	var bytes := Session.zip_dir(dir)
	check(bytes.size() > 0, "zip not empty")
	var r := ZIPReader.new()
	check_eq(r.open(dir + ".zip"), OK, "zip opens")
	var files := PackedStringArray()
	for f in r.get_files():
		if not f.ends_with("/"):  # ZIPPacker adds the directory entry itself
			files.append(f)
	check_eq(files.size(), 4, "four files")
	for name in ["timeseries.csv", "tree.nwk", "summary.json", "events.json"]:
		var inner: String = "test_zip_export/" + name
		check(files.has(inner), "has " + inner)
		if files.has(inner):
			check(r.read_file(inner) == FileAccess.get_file_as_bytes(dir + "/" + name), name + " unchanged")
	r.close()


func test_mutators_survive_save_and_load() -> void:
	var ids: PackedStringArray = ["fast_collapse", "lean_times"]
	var s := Session.new(3, ids, false, SMALL)
	check_eq(s.params.values["beta_locus"], Session.load_mutators()["lean_times"]["overrides"]["beta_locus"],
			"override applied")
	while s.sim.tick < 200 and s.sim.outcome == 0:
		if s.sim.tick == 30:
			s.issue({"type": "SHELTER", "cell_ids": Array(s.sim.cells.cell_id.slice(0, 5))})
		s.step()
	var doc: Dictionary = JSON.parse_string(JSON.stringify(s.save_log()))
	check_eq(Array(doc["mutators"]), ["fast_collapse", "lean_times"], "mutators in save header")
	var b: RefCounted = Session.replay(doc, s.sim.tick, SMALL)
	check_eq(b.sim.state_hash(), s.sim.state_hash(), "replayed with mutators")
	var plain := Session.new(3, [], false, SMALL)
	while plain.sim.tick < 200 and plain.sim.outcome == 0:
		if plain.sim.tick == 30:
			plain.issue({"type": "SHELTER", "cell_ids": Array(plain.sim.cells.cell_id.slice(0, 5))})
		plain.step()
	check(plain.sim.state_hash() != s.sim.state_hash(), "mutators changed the run")


func test_disabled_action_is_refused() -> void:
	var s := Session.new(1, ["no_shelter"], false, SMALL)
	var why := s.issue({"type": "SHELTER", "cell_ids": [s.sim.cells.cell_id[0]]})
	check_eq(why, "disabled by a mutator", "refusal reason")
	check_eq(s.log_events.size(), 0, "not logged")
	check_eq(s.issue({"type": "STRESS", "x": 3, "y": 3}), "", "other actions still work")


func test_dev_overrides_replay() -> void:
	var base: RefCounted = Session.build_params(PackedStringArray(), SMALL)
	var over := Session.parse_overrides(PackedStringArray(["init_q=0", "trait_mut_scale=0", "max_ticks=150"]), base)
	check_eq(typeof(over["max_ticks"]), TYPE_INT, "int key parsed as int")
	var s := Session.new(7, [], false, SMALL, over)
	s.run_until(150)
	check_eq(s.sim.tick <= 150, true, "max_ticks override applied")
	var doc: Dictionary = JSON.parse_string(JSON.stringify(s.save_log()))
	var b: RefCounted = Session.replay(doc, -1, SMALL)
	check_eq(b.sim.state_hash(), s.sim.state_hash(), "replay with dev overrides")
	check_eq(typeof(b.params.values["max_ticks"]), TYPE_INT, "int override stays int after JSON")
