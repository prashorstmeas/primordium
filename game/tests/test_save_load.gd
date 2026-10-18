extends "res://tests/base_test.gd"
## M6 acceptance: save at a random tick, "quit" (drop the session), load by replay, and the state
## hash equals the hash recorded at save time.

const Session := preload("res://ui/session.gd")
const Saves := preload("res://ui/saves.gd")
const SMALL := "res://tests/golden/params_small.compiled.json"
const DIR := "user://test_saves"


func _clean() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + f)


func _play_to(s: Session, tick: int) -> void:
	while s.sim.tick < tick and s.sim.outcome == 0:
		var ids: PackedInt64Array = s.sim.cells.cell_id
		match s.sim.tick:
			12: s.issue({"type": "SHELTER", "cell_ids": Array(ids.slice(0, 8))})
			30: s.issue({"type": "STRESS", "x": 9, "y": 11})
			45: s.issue({"type": "NAME_CLADE", "cell_ids": [ids[0]], "name": "Saved"})
			60: s.issue({"type": "RELOCATE", "cell_ids": Array(ids.slice(0, 4)), "x": 4, "y": 12})
		s.step()


func test_save_random_tick_quit_load() -> void:
	_clean()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261018  # a fixed "random" tick, so failures reproduce
	for trial in 3:
		var tick := rng.randi_range(61, 390)
		var s := Session.new(8 + trial, PackedStringArray(["lean_times"]), false, SMALL)
		_play_to(s, tick)
		var want_hash := s.sim.state_hash()
		var path := Saves.save(s, DIR)
		s = null  # quit
		var sidecar := Saves.read_hash(path)
		check_eq(sidecar, [tick, want_hash], "sidecar at tick %d" % tick)
		var loaded: RefCounted = Session.begin_replay(Saves.read(path), sidecar[0], SMALL)
		var frames := 0
		while not loaded.advance_replay(2):
			frames += 1
		check_eq(loaded.sim.tick, tick, "loaded tick")
		check_eq(loaded.sim.state_hash(), want_hash, "state hash after load at tick %d" % tick)
		check(loaded.bets.size() == 1, "bet restored")
	check_eq(Saves.list(DIR).size(), 3, "three saves listed")
	_clean()


func test_event_pending_at_save_is_kept() -> void:
	# Issue an event, save before the tick runs, load, step: same as never having saved.
	var a := Session.new(3, PackedStringArray(), false, SMALL)
	_play_to(a, 100)
	a.issue({"type": "STRESS", "x": 3, "y": 3})  # rejected (cooldown from tick 30): must reproduce too
	a.issue({"type": "NAME_CLADE", "cell_ids": [a.sim.cells.cell_id[0]], "name": "Pending"})  # accepted
	var path := Saves.save(a, DIR)
	var b: RefCounted = Session.replay(Saves.read(path), 100, SMALL)
	check_eq(b.sim.state_hash(), a.sim.state_hash(), "hash at save tick")
	for i in 20:
		a.step()
		b.step()
	check_eq(b.sim.state_hash(), a.sim.state_hash(), "hash 20 ticks after load")
	check_eq(b.sim.phylo.names.size(), a.sim.phylo.names.size(), "pending name applied")
	_clean()


func test_params_mismatch_is_reported() -> void:
	var s := Session.new(1, PackedStringArray(), false, SMALL)
	var doc: Dictionary = s.save_log()
	doc["params_sha256"] = "0000"
	check(Session.begin_replay(doc, 10, SMALL) == null, "mismatch refused")
	check(Session.replay_error.contains("different params"), "reason given")
