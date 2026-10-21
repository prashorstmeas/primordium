extends "res://tests/base_test.gd"
## Headless smoke test of the main scene (no display in CI/WSL): drives the UI through its own
## handlers (brush select, Shelter, Heat stress, Name clade, Max speed) to an ending card, then
## checks the twin comparison and export. Visual correctness stays on Eric's manual checklist.

const SMALL := "res://tests/golden/params_small.compiled.json"
const Score := preload("res://ui/score.gd")
const TEST_ACHIEVEMENTS := "user://test_ui_achievements.json"
const Session := preload("res://ui/session.gd")


func test_main_scene_full_run() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	check(main._new_run.visible, "new-run screen shown first")
	main._start_session(6, PackedStringArray(), SMALL)
	check(not main._new_run.visible and main._onboard.visible, "onboarding shown on start")
	for i in 3:
		main._process(0.1)
	var sim: RefCounted = main.session.sim
	check(sim.tick > 0, "ticks advance at 1x")
	# Select every cell around the first one, then shelter them.
	var x: int = sim.cells.x[0]
	var y: int = sim.cells.y[0]
	main.world_view.brush_radius = 3
	main._on_brush_dragged(x, y)
	check(main.world_view.selected.size() > 0, "brush selected cells")
	var picked: Array = main._selected_ids()
	main._on_action("SHELTER")
	main._process(0.1)
	# Name the same cells' lineage via the dialog.
	main.world_view.selected.clear()
	for cid: int in picked:
		if main.session.sim.cell_positions().has(cid):
			main.world_view.selected[cid] = true
	main._on_action("NAME_CLADE")
	main._name_edit.text = "Smoke clade"
	main._on_name_confirmed()
	main._name_dialog.hide()
	main._process(0.1)
	# Heat stress: action then click.
	main._on_action("STRESS")
	main._on_site_clicked(8, 10, MOUSE_BUTTON_LEFT)
	main._process(0.1)
	var kinds := {}
	for e: Dictionary in main.session.sim.event_log:
		if e["accepted"]:
			kinds[e["type"]] = true
	check(kinds.has("SHELTER") and kinds.has("NAME_CLADE") and kinds.has("STRESS"),
			"UI actions became accepted events: %s" % [kinds.keys()])
	# Inspect a cell.
	main._set_mode("inspect")
	var c: RefCounted = main.session.sim.cells
	main._on_site_clicked(c.x[0], c.y[0], MOUSE_BUTTON_LEFT)
	check(main.hud.inspect.text.begins_with("Cell "), "inspect readout")
	# Max speed to the ending.
	main.speed = 3
	var guard := 0
	while not main._ended and guard < 2000:
		main._process(0.016)
		guard += 1
	check(main._ended and main._ending.visible, "ending card shown")
	main.session.finish_twin()
	main._update_twin_card()
	check(main._twin_label.text.begins_with("With you:"), "twin comparison: " + main._twin_label.text)
	check(main._facts_text().contains("Score: "), "ending card shows the score")
	check(FileAccess.file_exists(TEST_ACHIEVEMENTS) or main._fresh_achievements.is_empty(),
			"achievements go to the test file")
	var dir: String = main.session.export("user://test_ui_smoke_export")
	for f in ["timeseries.csv", "tree.nwk", "summary.json", "events.json"]:
		check(FileAccess.file_exists(dir + "/" + f), "exported " + f)
	var summary: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/summary.json"))
	check(summary is Dictionary and summary["twin"] != null and summary["bets"].size() == 1,
			"summary has twin and one bet")
	check(FileAccess.get_file_as_string(dir + "/tree.nwk").contains("Smoke_clade"), "named clade in Newick")
	root.remove_child(main)
	main.free()


func test_mutator_disables_button() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	main._start_session(1, PackedStringArray(["no_shelter"]), SMALL)
	check(main.hud.buttons["SHELTER"].disabled, "shelter button disabled")
	main.world_view.selected[main.session.sim.cells.cell_id[0]] = true
	main._on_action("SHELTER")
	check_eq(main.session.log_events.size(), 0, "no event issued")
	check_eq(main.toast.text, "Disabled by a mutator.", "toast")
	main.session.abandon_twin()
	root.remove_child(main)
	main.free()


func test_f5_save_and_f9_load() -> void:
	var dir := "user://test_ui_saves"
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir + "/" + f)
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	main.saves_dir = dir
	main._load_params_path = SMALL
	main._start_session(9, PackedStringArray(), SMALL)
	main.session.run_until(37)
	main.world_view.selected[main.session.sim.cells.cell_id[0]] = true
	main._on_action("SHELTER")
	main.session.run_until(123)
	var want: String = main.session.sim.state_hash()
	main._on_save()
	check(main.toast.text.begins_with("Saved at tick 123"), "save toast: " + main.toast.text)
	main.session.run_until(200)  # play on past the save
	main._show_load_panel()
	check(main._load_panel.visible and main._load_list.item_count == 1, "one save listed")
	main._load_list.select(0)
	main._on_load_selected()
	check(main._loading != null and main._progress_panel.visible, "loading behind a progress bar")
	var guard := 0
	while main._loading != null and guard < 1000:
		main._process(0.016)
		guard += 1
	check_eq(main.session.sim.tick, 123, "loaded tick")
	check_eq(main.session.sim.state_hash(), want, "loaded hash")
	check(main.toast.text.contains("state hash verified"), "verify toast: " + main.toast.text)
	main.session.abandon_twin()
	root.remove_child(main)
	main.free()


func test_onboarding_cards_have_text() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	main._start_session(2, PackedStringArray(), SMALL)
	for i in 3:
		check(main._onboard.visible, "card %d visible" % i)
		check(main._onboard_title.text != "" and main._onboard_body.text.length() > 40, "card %d has text" % i)
		main._onboard_step += 1
		main._show_onboarding()
	check(not main._onboard.visible, "cards dismissed")
	main.session.abandon_twin()
	root.remove_child(main)
	main.free()


func _play_out(main: Control) -> void:
	main.paused = false
	main.speed = 3
	var guard := 0
	while not main._ended and guard < 3000:
		main._process(0.016)
		guard += 1


func test_rewind_twice_and_compare_endings() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	main._start_session(5, PackedStringArray(), SMALL)
	main.session.snapshot_every = 50
	_play_out(main)
	check(main._ended, "original run ended")
	var first_end: int = main.session.sim.tick
	# Rewind 1: from the original run's snapshot at tick 150.
	main._show_multiverse()
	check(main._mv_panel.visible and main._mv_snaps.item_count >= 3, "snapshots listed")
	main._mv_snaps.select(2)
	main._on_rewind()
	check_eq(main.current_branch, 1, "now on branch 1")
	check_eq(main.session.sim.tick, 150, "branch 1 starts at tick 150")
	main.session.issue({"type": "RELOCATE", "cell_ids": Array(main.session.sim.cells.cell_id.slice(0, 12)), "x": 12, "y": 13})
	_play_out(main)
	check(main._ended, "branch 1 ended")
	# Rewind 2: from branch 1's own latest snapshot.
	main._show_multiverse()
	main._mv_snaps.select(main._mv_snaps.item_count - 1)
	main._on_rewind()
	check_eq(main.current_branch, 2, "now on branch 2")
	check_eq(int(main.branches[2]["parent"]), 1, "branch 2 forks from branch 1")
	_play_out(main)
	check(main._ended, "branch 2 ended")
	main._show_multiverse()
	check_eq(main._mv_tree.item_count, 3, "three branches in the tree")
	var lines := PackedStringArray()
	for i in main._mv_tree.item_count:
		lines.append(main._mv_tree.get_item_text(i))
	check(lines[0].begins_with("Original run") and lines[0].contains("tick %d" % first_end), "original line: " + lines[0])
	check(lines[1].contains("Branch 1 from tick 150"), "branch 1 line: " + lines[1])
	check(lines[2].contains("Branch 2 from tick") and lines[2].contains("you are here"), "branch 2 line: " + lines[2])
	# Switch back to the original: its ending card returns.
	main._mv_tree.select(0)
	main._on_switch_branch()
	main._process(0.016)
	check(main._ended and main._ending.visible and main.session.sim.tick == first_end, "back on the original ending")
	main._reset_multiverse()
	root.remove_child(main)
	main.free()


## M8: the Web build has no system fonts to fall back on, so every non-ASCII character the UI
## can show must be in Godot's built-in font, or it renders as a box.
func test_ui_text_glyphs_in_builtin_font() -> void:
	var font := ThemeDB.fallback_font
	var paths := PackedStringArray()
	for f in DirAccess.get_files_at("res://ui"):
		if f.ends_with(".gd"):
			paths.append("res://ui/" + f)
	for f in DirAccess.get_files_at("res://data"):
		if f.ends_with(".json"):
			paths.append("res://data/" + f)
	check(paths.size() > 5, "found UI scripts and data files")
	for path in paths:
		var text := FileAccess.get_file_as_string(path)
		for i in text.length():
			var c := text.unicode_at(i)
			if c > 127 and not font.has_char(c):
				check(false, "%s: U+%04X (%s) is missing from the built-in font" % [path, c, char(c)])


## M8: with no threads (Web) the main scene steps the twin itself. It must never run ahead, and
## the ending card must fill in the comparison once the twin catches up, with no finish_twin().
func test_inline_twin_fills_ending_card() -> void:
	var was: bool = Session.inline_twin
	Session.inline_twin = true
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS  # never touch the player's real file
	root.add_child(main)
	main._start_session(6, PackedStringArray(), SMALL)
	check(main.session.twin_is_inline(), "twin runs inline")
	main._process(0.1)
	main._on_action("STRESS")
	main._on_site_clicked(8, 10, MOUSE_BUTTON_LEFT)
	main.speed = 3
	var guard := 0
	var ahead := false
	while not main._ended and guard < 2000:
		main._process(0.016)
		ahead = ahead or main.session.twin.tick > main.session.sim.tick
		guard += 1
	check(main._ended and main._ending.visible, "ending card shown")
	check(not ahead, "inline twin never ahead of the main run")
	guard = 0
	while not main._twin_label.text.begins_with("With you:") and guard < 2000:
		main._process(0.016)
		guard += 1
	check(main._twin_label.text.begins_with("With you:"), "twin comparison filled in: " + main._twin_label.text)
	check_eq(main.session.twin.tick, main.session.sim.tick, "twin stopped at the main run's end tick")
	root.remove_child(main)
	main.free()
	Session.inline_twin = was


## M10: "Today's seed" starts the seed of the day, tagged daily (MVP_SPEC §12.4).
func test_daily_button_starts_todays_seed() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS
	root.add_child(main)
	main._on_daily()
	check_eq(main.session.daily, Score.today_utc(), "session tagged with today's date")
	check_eq(main.session.run_seed, Score.daily_seed(Score.today_utc()), "seed of the day")
	check_eq(String(main.session.save_log().get("daily", "")), Score.today_utc(), "save header")
	main.session.abandon_twin()
	root.remove_child(main)
	main.free()
	DirAccess.remove_absolute(TEST_ACHIEVEMENTS)


## M11: the map picker starts the run on that map, the ending card names it, Play again keeps it,
## and the seed of the day stays on the default map whatever is picked.
func test_map_picker() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var main: Control = load("res://ui/main.tscn").instantiate()
	main.achievements_path = TEST_ACHIEVEMENTS
	root.add_child(main)
	check_eq(main._map_pick.item_count, Session.load_maps().size(), "every map listed")
	check_eq(main._selected_map(), "default", "default map preselected")
	main._select_map("restless")
	check(main._map_about.text.contains("flickers"), "description shown: " + main._map_about.text)
	main._seed_box.value = 5
	main._on_start()
	check_eq(main.session.map_id, "restless", "run on the picked map")
	check_eq(main.session.params_path, "res://data/params.restless.compiled.json", "map's params")
	check(main._facts_text().contains("on Restless"), "ending card names the map")
	var first: RefCounted = main.session
	main._on_play_again()
	check(main.session != first and main.session.map_id == "restless", "Play again keeps the map")
	main._on_daily()
	check_eq(main.session.map_id, "default", "daily seed on the default map")
	check(main._facts_text().contains("on Default vent"), "default named too")
	main._select_map("atlantis")  # unknown: a warning, and the pick stays
	check_eq(main._selected_map(), "restless", "unknown map ignored")
	main.session.abandon_twin()
	root.remove_child(main)
	main.free()
	DirAccess.remove_absolute(TEST_ACHIEVEMENTS)
