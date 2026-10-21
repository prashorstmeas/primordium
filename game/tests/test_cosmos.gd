extends "res://tests/base_test.gd"
## M12 opening (MVP_SPEC §14): runs through its four shots in order, skips from any shot, finishes
## exactly once, is UI-only (a run started after it is the same as one started without it), and plays
## on first launch only. Headless: this checks behaviour; the look is checked with screenshots.

const Cosmos := preload("res://ui/cosmos.gd")
const Session := preload("res://ui/session.gd")
const SMALL := "res://tests/golden/params_small.compiled.json"
const TEST_SETTINGS := "user://test_settings.json"
const TEST_ACHIEVEMENTS := "user://test_cosmos_achievements.json"


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _make(seed_value: int) -> Array:
	var c: Control = Cosmos.new(seed_value)
	c.set_process(false)  # the test drives the clock
	var count := [0]
	c.finished.connect(func() -> void: count[0] += 1)
	_root().add_child(c)
	return [c, count]


func _drop(c: Control) -> void:
	_root().remove_child(c)
	c.free()


func test_runs_through_every_shot_and_finishes_once() -> void:
	var made := _make(31)
	var c: Control = made[0]
	var seen: Array[int] = []
	var elapsed := 0.0
	while not c.done and elapsed < 120.0:
		if seen.is_empty() or seen[-1] != c.stage:
			seen.append(c.stage)
		c.advance(0.25)
		elapsed += 0.25
	check_eq(seen, [0, 1, 2, 3] as Array[int], "shots in order")
	check(absf(elapsed - Cosmos.length()) <= 0.25, "length %.2f vs %.2f" % [elapsed, Cosmos.length()])
	check(Cosmos.length() >= 45.0 and Cosmos.length() <= 60.0, "45-60 s")
	c.advance(5.0)
	check_eq(made[1][0], 1, "finished emitted exactly once")
	_drop(c)


func test_skip_from_every_shot() -> void:
	var starts := [0.0]
	for st: Array in Cosmos.STAGES:
		starts.append(starts[-1] + float(st[0]))
	for k in Cosmos.STAGES.size():
		var made := _make(31)
		var c: Control = made[0]
		c.advance(float(starts[k]) + 1.5)
		check_eq(c.stage, k, "in shot %d before skipping" % k)
		c.skip()
		c.skip()
		c.advance(30.0)
		check(c.done, "done after skip in shot %d" % k)
		check_eq(made[1][0], 1, "finished once after skip in shot %d" % k)
		_drop(c)


func test_same_seed_same_planet() -> void:
	var a: Control = _make(31)[0]
	var b: Control = _make(31)[0]
	var d: Control = _make(32)[0]
	check_eq(a._planet_seed, b._planet_seed, "same seed, same planet")
	check(a._planet_seed != d._planet_seed, "another seed, another planet")
	for c in [a, b, d]:
		_drop(c)


## The opening is UI only: a run that starts after it is bit-identical to one started without it.
func test_run_after_opening_is_unchanged() -> void:
	DirAccess.remove_absolute(TEST_SETTINGS)
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.settings_path = TEST_SETTINGS
	main.achievements_path = TEST_ACHIEVEMENTS
	main.force_intro = true
	_root().add_child(main)
	check(main._intro != null, "first launch plays the opening")
	main._intro.skip()
	check(main._intro == null and main._new_run.visible, "skip returns to the new-run screen")
	main._set_setting("intro_every_run", true)
	main._seed_box.value = 7
	main._begin(7, PackedStringArray(), "")
	check(main._intro != null, "opening before the run")
	check(main.session == null, "no session while the opening plays")
	main._intro.set_process(false)
	main._intro.advance(Cosmos.length() + 1.0)
	check(main._intro == null and main.session != null, "run starts when the opening ends")
	var fresh := Session.new(7)
	var start: String = fresh.sim.state_hash()
	check_eq(main.session.sim.state_hash(), start, "same state at tick 0")
	for i in 20:
		main.session.step()
		fresh.step()
	check_eq(main.session.sim.state_hash(), fresh.sim.state_hash(), "same state after 20 ticks")
	check(fresh.sim.state_hash() != start, "the 20 ticks changed the state")
	main.session.abandon_twin()
	_root().remove_child(main)
	main.free()
	# Second launch: the opening has been seen, so it doesn't play again.
	var again: Control = load("res://ui/main.tscn").instantiate()
	again.settings_path = TEST_SETTINGS
	again.achievements_path = TEST_ACHIEVEMENTS
	again.force_intro = true
	_root().add_child(again)
	check(again._intro == null, "no opening on the second launch")
	_root().remove_child(again)
	again.free()
	DirAccess.remove_absolute(TEST_SETTINGS)
	DirAccess.remove_absolute(TEST_ACHIEVEMENTS)
