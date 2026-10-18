extends "res://tests/base_test.gd"
## M7: snapshot round trip and branching. A snapshot restored and stepped N ticks must hash-equal
## the original run stepped N ticks with the same events.

const Session := preload("res://ui/session.gd")
const Snapshot := preload("res://sim/snapshot.gd")
const SMALL := "res://tests/golden/params_small.compiled.json"


static func scripted(s: Session, to_tick: int) -> PackedStringArray:
	var hashes := PackedStringArray()
	while s.sim.tick < to_tick and s.sim.outcome == 0:
		var ids: PackedInt64Array = s.sim.cells.cell_id
		match s.sim.tick:
			20: s.issue({"type": "SHELTER", "cell_ids": Array(ids.slice(0, 6))})
			70: s.issue({"type": "NAME_CLADE", "cell_ids": [ids[0]], "name": "Before"})
			130: s.issue({"type": "STRESS", "x": 8, "y": 11})
			160: s.issue({"type": "RELOCATE", "cell_ids": Array(ids.slice(0, 5)), "x": 3, "y": 13})
			210: s.issue({"type": "NAME_CLADE", "cell_ids": [ids[1]], "name": "After"})
		s.step()
		hashes.append(s.sim.state_hash())
	return hashes


## Re-issue the original's events from `from_tick` on, as a player would, recording hashes.
static func follow(b: RefCounted, log: Array[Dictionary], to_tick: int) -> PackedStringArray:
	var hashes := PackedStringArray()
	while b.sim.tick < to_tick and b.sim.outcome == 0:
		for e in log:
			if int(e["t"]) == b.sim.tick:
				var evt := e.duplicate(true)
				evt.erase("t")
				b.issue(evt)
		b.step()
		hashes.append(b.sim.state_hash())
	return hashes


func test_snapshot_round_trip_every_tick() -> void:
	var a := Session.new(2, PackedStringArray(), false, SMALL)
	a.snapshot_every = 50
	var full := scripted(a, 400)
	check_eq(Array(a.snapshot_ticks), [50, 100, 150, 200, 250, 300, 350], "snapshot ticks")
	for i in [1, 4]:  # tick 100 (before most events) and 250 (after all of them)
		var t: int = a.snapshot_ticks[i]
		var b: RefCounted = a.branch(i, false)
		check_eq(b.sim.tick, t, "restored tick")
		var tail := follow(b, a.log_events, a.sim.tick)
		check_eq(tail.size(), full.size() - t, "steps after restore from %d" % t)
		var first_bad := -1
		for k in tail.size():
			if tail[k] != full[t + k]:
				first_bad = t + k + 1
				break
		check_eq(first_bad, -1, "first tick whose hash differs, restoring at %d" % t)
		check_eq(b.sim.outcome_name(), a.sim.outcome_name(), "outcome")
		check_eq(b.sim.stats_history.size(), a.sim.stats_history.size(), "stats rows")
		check_eq(b.sim.event_log.size(), a.sim.event_log.size(), "event log size")
		check_eq(b.sim.export_newick(), a.sim.export_newick(), "newick from %d" % t)
	check(a.sim.phylo.names.size() == 2, "both names applied in the original")


func test_branch_diverges_and_original_is_untouched() -> void:
	var a := Session.new(4, PackedStringArray(), false, SMALL)
	a.snapshot_every = 50
	scripted(a, 300)
	var end_hash := a.sim.state_hash()
	var b: RefCounted = a.branch(2, false)  # tick 150
	check_eq(b.log_events.size(), 3, "branch keeps events before tick 150")
	check_eq(b.bets.size(), 1, "branch keeps the earlier bet only")
	check_eq(b.snapshots.size(), 3, "branch inherits snapshots up to its tick")
	b.issue({"type": "STRESS", "x": 2, "y": 14})  # rejected: stress cooldown from tick 130
	b.issue({"type": "RELOCATE", "cell_ids": Array(b.sim.cells.cell_id.slice(0, 10)), "x": 13, "y": 2})
	b.run_until(300)
	check(b.sim.state_hash() != end_hash, "branch diverged")
	check_eq(a.sim.state_hash(), end_hash, "original unchanged")
	var c: RefCounted = b.branch(b.snapshots.size() - 1, false)  # rewind the branch again
	check_eq(c.branch_tick, b.snapshot_ticks[-1], "second rewind from the branch")


func test_snapshot_cap_thins_old_ones() -> void:
	var a := Session.new(1, PackedStringArray(), false, SMALL)
	a.snapshot_every = 5
	a.run_until(400)
	check(a.snapshots.size() <= Session.SNAPSHOT_CAP, "cap %d holds (%d)" % [Session.SNAPSHOT_CAP, a.snapshots.size()])
	check_eq(a.snapshot_ticks[0], 5, "earliest snapshot kept")
	check(a.snapshot_ticks[-1] >= 390, "latest kept (%d)" % a.snapshot_ticks[-1])
	for i in range(1, a.snapshot_ticks.size()):
		check(a.snapshot_ticks[i] > a.snapshot_ticks[i - 1], "ticks ascending")


func test_snapshot_is_compressed() -> void:
	var a := Session.new(1, PackedStringArray(), false, SMALL)
	a.snapshot_every = 100
	a.run_until(100)
	var snap: PackedByteArray = a.snapshots[0]
	check(snap.size() < snap.decode_s64(0), "compressed %d < raw %d" % [snap.size(), snap.decode_s64(0)])
	check_eq(Snapshot.tick_of(snap), 100, "tick_of")
