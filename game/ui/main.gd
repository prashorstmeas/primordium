extends Control
## Main scene: frame loop, speed, input routing, new-run screen, onboarding and ending cards
## (MVP_SPEC §8-10, §12; ARCHITECTURE §10). The UI never writes Sim state except via events.
## Playtest launch options (after `--`): --seed=N --autostart --map=id --mutators=a,b --set=key=value ...
## --speed=1..4 (start speed) --quit-on-end (export the run to user://runs/ and quit when it ends)
## --daily (with --autostart: play today's seed, MVP_SPEC §12.4) --no-intro (never play the opening)

const Session := preload("res://ui/session.gd")
const WorldView := preload("res://ui/world_view.gd")
const Hud := preload("res://ui/hud.gd")
const CladePanel := preload("res://ui/clade_panel.gd")
const Plot := preload("res://ui/plot.gd")
const Stats := preload("res://sim/stats.gd")
const Saves := preload("res://ui/saves.gd")
const Score := preload("res://ui/score.gd")
const Cosmos := preload("res://ui/cosmos.gd")
const SETTINGS_PATH := "user://settings.json"

const SPEEDS := [10.0, 40.0, 160.0, -1.0]  # ticks/s for 1x, 4x, 16x; -1 = Max
const SPEED_NAMES: PackedStringArray = ["1×", "4×", "16×", "Max"]
const FRAME_BUDGET_MS := 12
const MODE_SELECT := "select"
const MODE_INSPECT := "inspect"
const MODE_RELOCATE := "relocate"
const MODE_STRESS := "stress"

const ONBOARDING := [  # untyped: a const Array[PackedStringArray] read back empty strings (Godot 4.7.2)
	["What you are looking at", "A hydrothermal vent chamber 4 billion years ago. Amber dots are leaky protocells living off the vent's natural proton gradient; cyan dots pump protons themselves. Press O to cycle the chemistry overlays."],
	["What you can do", "You can't edit cells. You choose where pressure falls: brush-select cells (B, mouse wheel for size), then Shelter (S), Relocate (R, then click a target) or apply Heat stress (H, click a site). Name a clade (N) to bet that it will take over."],
	["What is coming", "The vent flickers in stage 2 and dies in stage 3. Only lineages with tight membranes and their own pumps survive. If the survivors hold the LUCA checklist for 100 generations, their common ancestor becomes your LUCA."],
]
const ENDING_TEXT := {
	"WIN": ["Your LUCA", "Every living thing today shares an ancestor that made energy by pumping ions across a membrane. One hypothesis (Lane, Martin, Sojo and colleagues) is that early cells at alkaline vents were leaky and fed on a natural proton gradient; leaving the vent took tighter membranes and their own pumps. Recent estimates place LUCA around 4.2 billion years ago (Moody et al., 2024)."],
	"EXTINCTION": ["Extinction", "Most lineages that ever lived went extinct. Depending on one energy source is a trap when the environment changes: when the vent died, nobody here could power themselves."],
	"ERROR_CATASTROPHE": ["Error catastrophe", "Eigen's error threshold: the longest genome a lineage can keep shrinks as the copying error rate grows. Fidelity costs energy, but without it the genes fall apart faster than selection can purge them."],
	"TIMEOUT": ["The vent world persists", "Life never left it. Try sheltering pumpers before the collapse, or relocating founders. But beware: over-protected lineages stop purging broken genes, because selection that can't see genome quality can't improve it."],
}

var session: Session
var speed := 0
var paused := false
var mode := MODE_SELECT
var ticks_due := 0.0
var _clade_map := {}
var _clade_refresh_tick := -1
var _clade_names := -1
var _ended := false
var _last_export := ""
var _log_seen := 0
var _onboard_step := 0
var _dev_overrides := {}
var _start_speed := 0
var _quit_on_end := false
var saves_dir := Saves.DIR  # tests point this elsewhere
var _load_params_path := ""  # tests load against the small golden world
var _loading: RefCounted  # session being rebuilt by replay (F9), or null
var branches: Array[Dictionary] = []  # multiverse (M7): {id, parent, tick, session}, in creation order
var current_branch := 0
var _mv_panel := PanelContainer.new()
var _mv_tree := ItemList.new()
var _mv_snaps := ItemList.new()
var _loading_hash: Array = [-1, ""]
var _load_panel := PanelContainer.new()
var _load_list := ItemList.new()
var _load_saves: Array[Dictionary] = []
var _progress_panel := PanelContainer.new()
var _progress_label := Label.new()
var _progress_bar := ProgressBar.new()

var world_view: WorldView = WorldView.new()
var hud: Hud = Hud.new()
var clade_panel: CladePanel = CladePanel.new()
var toast := Label.new()
var _toast_until := 0
var _new_run := PanelContainer.new()
var _seed_box := SpinBox.new()
var _mutator_checks := {}
var _map_pick := OptionButton.new()
var _map_ids: PackedStringArray = []
var _map_about := Label.new()
var _achievements_label := Label.new()
var achievements_path := Score.ACHIEVEMENTS_PATH  # tests point this elsewhere
var _fresh_achievements := PackedStringArray()  # unlocked for the first time by the run on the ending card
var settings_path := SETTINGS_PATH  # tests point this elsewhere
var force_intro := false  # tests: allow the opening even headless
var _intro: Control  # the 3D opening while it plays (M12, MVP_SPEC §14), else null
var _no_intro := false
var _launch_auto := false
var _every_run_check := CheckBox.new()
var _onboard := PanelContainer.new()
var _onboard_title := Label.new()
var _onboard_body := Label.new()
var _ending := PanelContainer.new()
var _ending_body := VBoxContainer.new()
var _twin_label := Label.new()
var _ending_plot: Plot = Plot.new()
var _name_dialog := ConfirmationDialog.new()
var _name_edit := LineEdit.new()
var _name_preview := Label.new()


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	world_view.position = Vector2(8, 8)
	add_child(world_view)
	hud.position = Vector2(600, 8)
	hud.custom_minimum_size = Vector2(670, 580)
	add_child(hud)
	clade_panel.position = Vector2(8, 594)
	clade_panel.custom_minimum_size = Vector2(1264, 118)
	add_child(clade_panel)
	toast.position = Vector2(16, 560)
	toast.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
	add_child(toast)
	world_view.site_clicked.connect(_on_site_clicked)
	world_view.brush_dragged.connect(_on_brush_dragged)
	hud.action_pressed.connect(_on_action)
	_build_name_dialog()
	_build_onboarding()
	_build_ending()
	_build_load_panels()
	_build_multiverse_panel()
	_build_new_run()
	_show_new_run()
	_apply_launch_args()
	if _intro_allowed() and not _launch_auto and not bool(_settings().get("intro_seen", false)):
		_play_intro(int(_seed_box.value), Callable())  # first launch


func _apply_launch_args() -> void:
	var sets := PackedStringArray()
	var ids := PackedStringArray()
	var auto := false
	var daily := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			_seed_box.value = int(a.substr(7))
		elif a.begins_with("--set="):
			sets.append(a.substr(6))
		elif a.begins_with("--map="):
			_select_map(a.substr(6))
		elif a.begins_with("--mutators="):
			ids = a.substr(11).split(",", false)
		elif a == "--autostart":
			auto = true
		elif a == "--daily":
			daily = true
		elif a.begins_with("--speed="):
			_start_speed = clampi(int(a.substr(8)) - 1, 0, SPEEDS.size() - 1)
		elif a == "--quit-on-end":
			_quit_on_end = true
		elif a == "--no-intro":
			_no_intro = true
	_dev_overrides = Session.parse_overrides(sets, Session.build_params(PackedStringArray()))
	for mid in ids:
		if _mutator_checks.has(mid):
			_mutator_checks[mid].button_pressed = true
	_launch_auto = auto
	if auto and daily:
		_on_daily()
	elif auto:
		_on_start()


func _exit_tree() -> void:
	_reset_multiverse()
	if session != null:
		session.abandon_twin()


# --- screens ---------------------------------------------------------------------------

func _panel(node: PanelContainer, rect: Rect2) -> void:
	var style := StyleBoxFlat.new()  # opaque, so the HUD doesn't show through cards
	style.bg_color = Color(0.09, 0.1, 0.14)
	style.border_color = Color(0.3, 0.34, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(14)
	node.add_theme_stylebox_override("panel", style)
	node.position = rect.position
	node.custom_minimum_size = rect.size
	node.visible = false
	add_child(node)


func _build_new_run() -> void:
	_panel(_new_run, Rect2(340, 140, 600, 420))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = "Primordium: Vent to LUCA"
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)
	var seed_row := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "Seed"
	seed_row.add_child(sl)
	_seed_box.min_value = 1
	_seed_box.max_value = 999999
	_seed_box.value = 1
	seed_row.add_child(_seed_box)
	box.add_child(seed_row)
	var map_row := HBoxContainer.new()
	var mapl := Label.new()
	mapl.text = "Vent map"
	map_row.add_child(mapl)
	for m: Dictionary in Session.load_maps():
		_map_ids.append(m["id"])
		_map_pick.add_item(m["name"])
		_map_pick.set_item_tooltip(_map_pick.item_count - 1, m["description"])
	_map_pick.item_selected.connect(func(_i: int) -> void: _update_map_about())
	map_row.add_child(_map_pick)
	box.add_child(map_row)
	_map_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_about.custom_minimum_size = Vector2(570, 0)
	_map_about.add_theme_color_override("font_color", Color(0.7, 0.74, 0.82))
	box.add_child(_map_about)
	_update_map_about()
	var ml := Label.new()
	ml.text = "Mutators (optional, stackable)"
	box.add_child(ml)
	var table := Session.load_mutators()
	for mid: String in table:
		var cb := CheckBox.new()
		cb.text = "%s: %s" % [table[mid]["name"], table[mid]["description"]]
		_mutator_checks[mid] = cb
		box.add_child(cb)
	var row := HBoxContainer.new()
	var start := Button.new()
	start.text = "Start"
	start.pressed.connect(_on_start)
	row.add_child(start)
	var daily := Button.new()
	daily.text = "Today's seed (%s, UTC)" % Score.today_utc()
	daily.tooltip_text = "Everyone gets the same seed today, always on the Default vent map."
	daily.pressed.connect(_on_daily)
	row.add_child(daily)
	box.add_child(row)
	var intro_row := HBoxContainer.new()
	var watch := Button.new()
	watch.text = "Watch the opening"
	watch.pressed.connect(func() -> void: _play_intro(int(_seed_box.value), _show_new_run))
	intro_row.add_child(watch)
	_every_run_check.text = "Play the opening before each run"
	_every_run_check.button_pressed = bool(_settings().get("intro_every_run", false))
	_every_run_check.toggled.connect(func(on: bool) -> void: _set_setting("intro_every_run", on))
	intro_row.add_child(_every_run_check)
	box.add_child(intro_row)
	_achievements_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_achievements_label.custom_minimum_size = Vector2(570, 0)
	box.add_child(_achievements_label)
	_new_run.add_child(box)


func _show_new_run() -> void:
	var have := Score.load_unlocked(achievements_path)
	_achievements_label.text = "Achievements: %d of %d unlocked" % [have.size(), Score.ACHIEVEMENTS.size()]
	_new_run.visible = true
	_ending.visible = false
	_onboard.visible = false


func _selected_map() -> String:
	return _map_ids[maxi(_map_pick.selected, 0)]


func _select_map(id: String) -> void:
	var i := _map_ids.find(id)
	if i < 0:
		push_warning("unknown map %s; keeping %s" % [id, _selected_map()])
		return
	_map_pick.select(i)
	_update_map_about()


func _update_map_about() -> void:
	_map_about.text = Session.load_maps()[maxi(_map_pick.selected, 0)]["description"]


func _checked_mutators() -> PackedStringArray:
	var ids := PackedStringArray()
	for mid: String in _mutator_checks:
		if _mutator_checks[mid].button_pressed:
			ids.append(mid)
	return ids


func _on_start() -> void:
	_begin(int(_seed_box.value), _checked_mutators(), "", _selected_map())


## The seed of the day (MVP_SPEC §12.4), with whatever mutators are ticked. Always the default map,
## so everyone's daily run is on the same world.
func _on_daily() -> void:
	var date := Score.today_utc()
	_seed_box.value = Score.daily_seed(date)
	_begin(Score.daily_seed(date), _checked_mutators(), date, Session.DEFAULT_MAP)


## Start a run, after the opening when "Play the opening before each run" is on. The sim session is
## created only once the opening has finished, so the opening can't affect it.
func _begin(seed_value: int, ids: PackedStringArray, daily: String, map: String = Session.DEFAULT_MAP) -> void:
	if _intro_allowed() and not _launch_auto and bool(_settings().get("intro_every_run", false)):
		_play_intro(seed_value, func() -> void: _start_session(seed_value, ids, "", daily, map))
	else:
		_start_session(seed_value, ids, "", daily, map)


# --- the opening (M12) ----------------------------------------------------------------------

## Never headless (tests, CI, --quit-on-end checks) unless a test forces it, and never with --no-intro.
func _intro_allowed() -> bool:
	if force_intro:
		return true
	return DisplayServer.get_name() != "headless" and not _no_intro and not _quit_on_end


## Play the opening for this seed, then call `then` (or show the new-run screen).
func _play_intro(seed_value: int, then: Callable) -> void:
	if _intro != null:
		return
	_new_run.visible = false
	_intro = Cosmos.new(seed_value)
	add_child(_intro)
	_intro.finished.connect(func() -> void: _end_intro(then), CONNECT_ONE_SHOT)


func _end_intro(then: Callable) -> void:
	_intro.queue_free()
	_intro = null
	_set_setting("intro_seen", true)
	if then.is_valid():
		then.call()
	else:
		_show_new_run()


func _settings() -> Dictionary:
	if not FileAccess.file_exists(settings_path):
		return {}
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(settings_path))
	return doc if doc is Dictionary else {}


func _set_setting(key: String, value: Variant) -> void:
	var s := _settings()
	s[key] = value
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(s, " ") + "\n")
	f.close()


func _start_session(seed_value: int, ids: PackedStringArray, params_path: String = "", daily: String = "",
		map: String = Session.DEFAULT_MAP) -> void:
	_reset_multiverse()
	var s := Session.new(seed_value, ids, true, params_path, _dev_overrides, map)
	s.daily = daily
	_adopt_session(s)
	branches.append({"id": 0, "parent": -1, "tick": 0, "session": session})
	current_branch = 0
	speed = _start_speed
	_onboard_step = 0
	_show_onboarding()


func _adopt_session(s: RefCounted) -> void:
	if session != null and session != s and not _in_multiverse(session):
		session.abandon_twin()
	session = s
	world_view.set_sim(session.sim)
	hud.set_session(session)
	clade_panel.session = session
	_clade_map = {}
	_clade_refresh_tick = -1
	_clade_names = -1
	_ended = false
	_log_seen = 0
	_last_export = ""
	paused = false
	speed = 0
	ticks_due = 0.0
	_set_mode(MODE_SELECT)
	_new_run.visible = false
	_ending.visible = false
	_onboard.visible = false
	_log_seen = session.sim.event_log.size()
	world_view.refresh(true)


func _build_onboarding() -> void:
	_panel(_onboard, Rect2(110, 30, 380, 190))  # over the empty ocean, not the vent
	var box := VBoxContainer.new()
	_onboard_title.add_theme_font_size_override("font_size", 18)
	box.add_child(_onboard_title)
	_onboard_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_onboard_body.custom_minimum_size = Vector2(340, 110)
	box.add_child(_onboard_body)
	var next := Button.new()
	next.text = "Got it"
	next.focus_mode = Control.FOCUS_NONE
	next.pressed.connect(func() -> void:
		_onboard_step += 1
		_show_onboarding())
	box.add_child(next)
	_onboard.add_child(box)


func _show_onboarding() -> void:
	if _onboard_step >= ONBOARDING.size():
		_onboard.visible = false
		return
	var card: Array = ONBOARDING[_onboard_step]
	_onboard_title.text = card[0]
	_onboard_body.text = card[1]
	_onboard.visible = true


func _build_ending() -> void:
	_panel(_ending, Rect2(140, 40, 1000, 640))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(980, 620)
	_ending_body.custom_minimum_size = Vector2(960, 0)
	scroll.add_child(_ending_body)
	_ending.add_child(scroll)


func _show_ending() -> void:
	for ch in _ending_body.get_children():
		_ending_body.remove_child(ch)
		if ch != _twin_label and ch != _ending_plot:
			ch.queue_free()
	var name: String = session.sim.outcome_name()
	_fresh_achievements = Score.unlock(Score.achievements(session.summary()), achievements_path)
	var title := Label.new()
	title.text = ENDING_TEXT[name][0]
	title.add_theme_font_size_override("font_size", 26)
	_ending_body.add_child(title)
	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(940, 0)
	body.text = ENDING_TEXT[name][1]
	_ending_body.add_child(body)
	var facts := Label.new()
	facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	facts.custom_minimum_size = Vector2(940, 0)
	facts.text = _facts_text()
	_ending_body.add_child(facts)
	_ending_body.add_child(_twin_label)
	_ending_plot.custom_minimum_size = Vector2(940, 160)
	_ending_body.add_child(_ending_plot)
	_update_twin_card()
	var row := HBoxContainer.new()
	var specs: Array = [["Play again (new seed)", _on_play_again], ["Replay this seed", _on_replay_seed],
			["Rewind… [K]", _show_multiverse], ["Export run [E]", _on_export], ["Open folder", _on_open_folder],
			["New run screen", _show_new_run]]
	if OS.has_feature("web"):
		specs.remove_at(4)  # user:// is IndexedDB in the browser; Export downloads a .zip instead
	for spec: Array in specs:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		row.add_child(b)
	_ending_body.add_child(row)
	_ending.visible = true


func _facts_text() -> String:
	var lines := PackedStringArray()
	var sim: RefCounted = session.sim
	lines.append("Seed %d%s on %s · ended at tick %d · final state hash %s" % [session.run_seed,
			" (seed of the day %s)" % session.daily if session.daily != "" else "",
			Session.map_name(session.map_id), sim.tick, sim.state_hash()])
	if not session.mutator_ids.is_empty():
		var table := Session.load_mutators()
		var names := PackedStringArray()
		for mid in session.mutator_ids:
			names.append(table[mid]["name"])
		lines.append("Mutators: " + ", ".join(names))
	var luca: Dictionary = session.luca_info()
	if not luca.is_empty():
		var tr: Dictionary = luca["traits"]
		lines.append(("Your LUCA: node %d, born at tick %d, generation %d. Traits p %.2f, q %.2f, r %.2f; "
				+ "genome %d loci, %.0f%% functional.") % [luca["id"], luca["birth_tick"], luca["gen"], tr["p"],
				tr["q"], tr["r"], luca["L"], 100.0 * float(luca["func_frac"])])
	var bets: Array[Dictionary] = session.bet_results()
	if bets.is_empty():
		lines.append("No bets placed. Next time, name a small clade you think will take over.")
	else:
		lines.append("Bets (pays if the clade holds ≥ 50% of cells at the end):")
		for b in bets:
			lines.append("  %s · named at tick %d with %d%%, ended with %d%%: %d points" % [b["name"],
					b["tick"], roundi(100.0 * b["share"]), roundi(100.0 * b["final_share"]), b["payout"]])
		lines.append("  Total: %d points" % session.bet_total())
	var summ: Dictionary = session.summary()
	var sc: Dictionary = summ.get("score", Score.score(summ))
	var parts := PackedStringArray()
	for k: String in Score.PART_NAMES:
		parts.append("%s %d" % [Score.PART_NAMES[k], sc[k]])
	lines.append("Score: %d  (%s)" % [sc["total"], " · ".join(parts)])
	var got := Score.achievements(summ)
	for a in got:
		lines.append("  Achievement: %s%s" % [Score.ACHIEVEMENT_NAMES[a], "  (new!)" if _fresh_achievements.has(a) else ""])
	return "\n".join(lines)


func _update_twin_card() -> void:
	var sim: RefCounted = session.sim
	var accepted := 0
	for e: Dictionary in sim.event_log:
		if e["accepted"] and e["type"] != "NAME_CLADE":
			accepted += 1
	var guides := PackedInt64Array([sim.params.values["stage1_end"], sim.params.values["stage2_end"],
			int(sim.params.values["stage2_end"]) + int(sim.params.values["wane_ticks"])])
	if accepted == 0:
		_twin_label.text = "History without you: you let evolution run alone."
		_ending_plot.set_data(sim.stats_history, [], guides)
		return
	if not session.poll_twin():
		var pr: PackedInt64Array = session.twin_progress()
		_twin_label.text = "History without you: simulating… tick %d of %d" % [pr[0], pr[1]]
		_ending_plot.set_data(sim.stats_history, [], guides)
		return
	var tw: RefCounted = session.twin
	_twin_label.text = "With you: %s · Without you: %s" % [_outcome_phrase(sim), _outcome_phrase(tw)]
	_ending_plot.set_data(sim.stats_history, tw.stats_history, guides)


static func _outcome_phrase(s: RefCounted) -> String:
	match s.outcome_name():
		"WIN": return "LUCA at tick %d" % s.tick
		"EXTINCTION": return "extinct at tick %d" % s.tick
		"ERROR_CATASTROPHE": return "error catastrophe at tick %d" % s.tick
		"TIMEOUT": return "still at the vent at tick %d" % s.tick
	return "still running at tick %d" % s.tick


func _on_play_again() -> void:
	_start_session(randi_range(1, 999999), session.mutator_ids, "", "", session.map_id)  # UI-side randomness only


func _on_replay_seed() -> void:
	_start_session(session.run_seed, session.mutator_ids, "", session.daily, session.map_id)


func _on_export() -> void:
	if session == null:
		return
	if session.sim.outcome != Stats.RUNNING:
		if session.twin_is_inline() and not session.poll_twin():
			_show_toast("History without you is still simulating; export when it has finished.")
			return  # finishing an inline twin here would freeze the page until it catches up
		session.finish_twin()
	_last_export = session.export()
	if OS.has_feature("web"):
		var name := _last_export.get_file() + ".zip"
		JavaScriptBridge.download_buffer(Session.zip_dir(_last_export), name, "application/zip")
		_show_toast("Downloaded " + name)
		return
	_show_toast("Exported to " + ProjectSettings.globalize_path(_last_export))


func _on_open_folder() -> void:
	if _last_export == "":
		_on_export()
	OS.shell_open(ProjectSettings.globalize_path(_last_export))


func _build_name_dialog() -> void:
	_name_dialog.title = "Name clade"
	var box := VBoxContainer.new()
	_name_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_preview.custom_minimum_size = Vector2(440, 0)
	box.add_child(_name_preview)
	_name_edit.max_length = 24
	_name_edit.placeholder_text = "Clade name"
	box.add_child(_name_edit)
	_name_dialog.add_child(box)
	_name_dialog.register_text_enter(_name_edit)
	_name_dialog.confirmed.connect(_on_name_confirmed)
	add_child(_name_dialog)


## What naming the selection would bet on (MVP_SPEC §12.1), so the player sees the stakes.
func _bet_preview() -> String:
	var cand: Dictionary = session._bet_candidate({"cell_ids": _selected_ids()})
	if cand.is_empty():
		return "None of the selected cells are alive."
	var share: float = cand["share"]
	var text := "Name the lineage of the selected cells (1-24 characters).\n"
	text += "It holds %d%% of living cells now. If it ends with ≥ 50%%, the bet pays %d points." % [
			roundi(100.0 * share), roundi(100.0 * (1.0 - share))]
	if int(cand["node"]) == 0:
		text += "\nThese cells share only the original ancestor: select a smaller, related group for a real bet."
	return text


func _on_name_confirmed() -> void:
	var name := _name_edit.text.strip_edges()
	if name.is_empty():
		_show_toast("A name needs at least one character.")
		return
	_issue({"type": "NAME_CLADE", "cell_ids": _selected_ids(), "name": name})
	world_view.selected.clear()


# --- input -----------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _name_dialog.visible or _loading != null or _intro != null:
		return
	if (event as InputEventKey).keycode == KEY_F9:
		_show_load_panel()
		get_viewport().set_input_as_handled()
		return
	if session == null or _load_panel.visible or _mv_panel.visible:
		return
	match (event as InputEventKey).keycode:
		KEY_SPACE: paused = not paused
		KEY_1: speed = 0
		KEY_2: speed = 1
		KEY_3: speed = 2
		KEY_4: speed = 3
		KEY_B: _set_mode(MODE_SELECT)
		KEY_I: _set_mode(MODE_INSPECT)
		KEY_S: _on_action("SHELTER")
		KEY_R: _on_action("RELOCATE")
		KEY_H: _on_action("STRESS")
		KEY_N: _on_action("NAME_CLADE")
		KEY_O: world_view.overlay = (world_view.overlay + 1) % WorldView.OVERLAYS.size()
		KEY_E: _on_export()
		KEY_F5: _on_save()
		KEY_K: _show_multiverse()
		KEY_ESCAPE:
			world_view.selected.clear()
			_set_mode(MODE_SELECT)
		_: return
	world_view.refresh(true)
	get_viewport().set_input_as_handled()


func _set_mode(m: String) -> void:
	mode = m
	world_view.brush_visible = m == MODE_SELECT


func _selected_ids() -> Array:
	var ids: Array = world_view.selected.keys()
	ids.sort()
	return ids


func _on_action(kind: String) -> void:
	if session == null or _ended:
		return
	if session.disabled.has(kind):
		_show_toast("Disabled by a mutator.")
		return
	match kind:
		"SHELTER":
			if world_view.selected.is_empty():
				_show_toast("Brush-select cells first (B).")
				return
			_issue({"type": "SHELTER", "cell_ids": _selected_ids()})
			world_view.selected.clear()
		"RELOCATE":
			if world_view.selected.is_empty():
				_show_toast("Brush-select up to %d cells first, then press R." % session.params.values["relocate_max"])
				return
			_set_mode(MODE_RELOCATE)
			_show_toast("Click the target site for the selected cells.")
		"STRESS":
			_set_mode(MODE_STRESS)
			_show_toast("Click the centre of the heat-stress zone.")
		"NAME_CLADE":
			if world_view.selected.is_empty():
				_show_toast("Brush-select the cells whose lineage you want to name.")
				return
			_name_edit.text = ""
			_name_preview.text = _bet_preview()
			_name_dialog.popup_centered(Vector2i(480, 200))
			_name_edit.call_deferred("grab_focus")
	world_view.refresh(true)


func _on_site_clicked(x: int, y: int, button: int) -> void:
	if session == null or _ended:
		return
	match mode:
		MODE_SELECT:
			if button == MOUSE_BUTTON_RIGHT:
				for cid in world_view.cells_in_brush(x, y):
					world_view.selected.erase(cid)
			else:
				_on_brush_dragged(x, y)
		MODE_INSPECT:
			var best := -1
			var c: RefCounted = session.sim.cells
			for k in c.size():
				if c.x[k] == x and c.y[k] == y:
					best = k
					break
			hud.show_cell(best)
		MODE_RELOCATE:
			_issue({"type": "RELOCATE", "cell_ids": _selected_ids(), "x": x, "y": y})
			world_view.selected.clear()
			_set_mode(MODE_SELECT)
		MODE_STRESS:
			_issue({"type": "STRESS", "x": x, "y": y})
			_set_mode(MODE_SELECT)
	world_view.refresh(true)


func _on_brush_dragged(x: int, y: int) -> void:
	if mode != MODE_SELECT or session == null:
		return
	for cid in world_view.cells_in_brush(x, y):
		world_view.selected[cid] = true
	world_view.refresh(true)


func _issue(evt: Dictionary) -> void:
	var why := session.issue(evt)
	if why != "":
		_show_toast(why)


func _show_toast(text: String) -> void:
	toast.text = text
	_toast_until = Time.get_ticks_msec() + 3500


# --- frame loop ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _intro != null:
		return
	if _loading != null:
		_advance_load()
		return
	if session == null:
		return
	if _ended:
		var waiting: bool = session.twin != null and session.twin_summary() == null
		session.step_twin(FRAME_BUDGET_MS)  # an inline twin may finish here, so check before it
		if _ending.visible and waiting:
			_update_twin_card()
		return
	var t0 := Time.get_ticks_msec()
	# An inline twin (no threads) that is behind steps first, for up to half the frame budget, so
	# it keeps pace at Max speed instead of leaving a long catch-up for the ending card.
	@warning_ignore("integer_division")
	session.step_twin(FRAME_BUDGET_MS / 2)
	if not paused:
		var tps: float = SPEEDS[speed]
		if tps < 0.0:
			while Time.get_ticks_msec() - t0 < FRAME_BUDGET_MS and session.sim.outcome == Stats.RUNNING:
				session.step()
		else:
			ticks_due = minf(ticks_due + tps * delta, tps)  # drop backlog older than 1 s
			while ticks_due >= 1.0 and Time.get_ticks_msec() - t0 < FRAME_BUDGET_MS \
					and session.sim.outcome == Stats.RUNNING:
				session.step()
				ticks_due -= 1.0
	session.step_twin(FRAME_BUDGET_MS - (Time.get_ticks_msec() - t0))
	_report_rejections()
	if session.sim.tick >= int(session.params.values["stage1_end"]):
		_onboard.visible = false
	if session.sim.tick - _clade_refresh_tick >= 10 or _clade_refresh_tick < 0 \
			or session.sim.phylo.names.size() != _clade_names:
		_clade_map = clade_panel.clade_map()
		world_view.clade_of_node = _clade_map
		clade_panel.refresh(_clade_map)
		_clade_names = session.sim.phylo.names.size()
		_clade_refresh_tick = session.sim.tick
	world_view.refresh()
	var mode_text: String = {"select": "Brush: drag to select, right-click to deselect, wheel for size (%d selected)" % world_view.selected.size(),
			"inspect": "Inspect: click a site", "relocate": "Relocate: click the target site",
			"stress": "Heat stress: click a site"}[mode]
	hud.refresh(("Paused" if paused else SPEED_NAMES[speed]) + "   Overlay: " + WorldView.OVERLAYS[world_view.overlay],
			mode_text)
	if Time.get_ticks_msec() > _toast_until:
		toast.text = ""
	if session.sim.outcome != Stats.RUNNING:
		_ended = true
		session.request_twin_finish()
		_show_ending()
		if _quit_on_end:
			session.finish_twin()
			var dir := session.export()
			print("primordium: %s at tick %d, state hash %s; exported to %s" % [session.sim.outcome_name(),
					session.sim.tick, session.sim.state_hash(), ProjectSettings.globalize_path(dir)])
			get_tree().quit()


func _report_rejections() -> void:
	var log: Array[Dictionary] = session.sim.event_log
	for i in range(_log_seen, log.size()):
		if not log[i]["accepted"]:
			_show_toast("%s rejected: %s" % [String(log[i]["type"]).capitalize(), log[i]["reason"]])
	_log_seen = log.size()


# --- save / load (M6, ARCHITECTURE §6) --------------------------------------------------

func _on_save() -> void:
	var path := Saves.save(session, saves_dir)
	_show_toast("Saved at tick %d: %s" % [session.sim.tick, path.get_file()])


func _build_load_panels() -> void:
	_panel(_load_panel, Rect2(340, 140, 600, 420))
	var box := VBoxContainer.new()
	var title := Label.new()
	title.text = "Load a saved run (replays its events)"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	_load_list.custom_minimum_size = Vector2(580, 300)
	_load_list.item_activated.connect(func(_i: int) -> void: _on_load_selected())
	box.add_child(_load_list)
	var row := HBoxContainer.new()
	var load_b := Button.new()
	load_b.text = "Load"
	load_b.pressed.connect(_on_load_selected)
	row.add_child(load_b)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func() -> void: _load_panel.visible = false)
	row.add_child(cancel)
	box.add_child(row)
	_load_panel.add_child(box)
	_panel(_progress_panel, Rect2(390, 300, 500, 100))
	var pbox := VBoxContainer.new()
	pbox.add_child(_progress_label)
	_progress_bar.custom_minimum_size = Vector2(480, 20)
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.0
	pbox.add_child(_progress_bar)
	_progress_panel.add_child(pbox)


func _show_load_panel() -> void:
	_load_saves = Saves.list(saves_dir)
	_load_list.clear()
	if _load_saves.is_empty():
		_load_list.add_item("No saves yet. Press F5 during a run.")
		_load_list.set_item_disabled(0, true)
	for sv in _load_saves:
		var muts := "" if sv["mutators"].is_empty() else "   [" + ", ".join(PackedStringArray(sv["mutators"])) + "]"
		var map := "" if sv["map"] == Session.DEFAULT_MAP else "   " + Session.map_name(sv["map"])
		_load_list.add_item("%s   seed %d   tick %d%s%s" % [sv["name"].get_slice("_seed", 0), sv["seed"], sv["tick"],
				map, muts])
	_load_panel.visible = true
	paused = true


func _on_load_selected() -> void:
	var sel := _load_list.get_selected_items()
	if sel.is_empty() or _load_saves.is_empty():
		return
	var sv: Dictionary = _load_saves[sel[0]]
	_loading_hash = Saves.read_hash(sv["path"])
	var target: int = _loading_hash[0] if _loading_hash[0] >= 0 else int(sv["tick"])
	_loading = Session.begin_replay(Saves.read(sv["path"]), target, _load_params_path, true)
	_load_panel.visible = false
	if _loading == null:
		_show_toast(Session.replay_error)
		return
	_progress_panel.visible = true
	_progress_label.text = "Replaying seed %d to tick %d…" % [sv["seed"], target]


func _advance_load() -> void:
	var done: bool = _loading.advance_replay(FRAME_BUDGET_MS)
	var target: int = _loading_hash[0] if _loading_hash[0] > 0 else 1
	_progress_bar.value = clampf(float(_loading.sim.tick) / target, 0.0, 1.0)
	if not done:
		return
	var s: RefCounted = _loading
	_loading = null
	_progress_panel.visible = false
	_adopt_session(s)
	paused = true
	print("primordium: loaded seed %d at tick %d, state hash %s (save: %s)" % [s.run_seed, s.sim.tick,
			s.sim.state_hash(), _loading_hash[1] if _loading_hash[1] != "" else "no sidecar"])
	if _loading_hash[1] == "":
		_show_toast("Loaded at tick %d (no .hash sidecar to verify against). Space to resume." % s.sim.tick)
	elif s.sim.state_hash() == _loading_hash[1]:
		_show_toast("Loaded at tick %d; state hash verified. Space to resume." % s.sim.tick)
	else:
		_show_toast("Loaded at tick %d, but the state hash differs from the save. Please report this." % s.sim.tick)


# --- multiverse (M7) --------------------------------------------------------------------

func _in_multiverse(s: RefCounted) -> bool:
	for b in branches:
		if b["session"] == s:
			return true
	return false


func _reset_multiverse() -> void:
	for b in branches:
		b["session"].abandon_twin()
	branches.clear()
	current_branch = 0


func _build_multiverse_panel() -> void:
	_panel(_mv_panel, Rect2(200, 60, 880, 600))
	var box := VBoxContainer.new()
	var title := Label.new()
	title.text = "Multiverse: rewind to a snapshot to start a new branch"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	var cols := HBoxContainer.new()
	var left := VBoxContainer.new()
	var lt := Label.new()
	lt.text = "Branches"
	left.add_child(lt)
	_mv_tree.custom_minimum_size = Vector2(560, 470)
	left.add_child(_mv_tree)
	cols.add_child(left)
	var right := VBoxContainer.new()
	var rt := Label.new()
	rt.text = "Snapshots of this branch"
	right.add_child(rt)
	_mv_snaps.custom_minimum_size = Vector2(280, 470)
	right.add_child(_mv_snaps)
	cols.add_child(right)
	box.add_child(cols)
	var row := HBoxContainer.new()
	for spec: Array in [["Rewind to selected snapshot", _on_rewind], ["Switch to selected branch", _on_switch_branch],
			["Close", func() -> void: _mv_panel.visible = false]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		row.add_child(b)
	box.add_child(row)
	_mv_panel.add_child(box)


func _branch_line(b: Dictionary, depth: int) -> String:
	var s: RefCounted = b["session"]
	var head := "%s%s%s" % ["    ".repeat(depth), "» " if depth > 0 else "", "Original run" if b["id"] == 0
			else "Branch %d from tick %d" % [b["id"], b["tick"]]]
	var state := ""
	match s.sim.outcome_name():
		"RUNNING": state = "running, tick %d" % s.sim.tick
		"WIN":
			var l: Dictionary = s.luca_info()
			state = "LUCA at tick %d (p %.2f, q %.2f, r %.2f)" % [s.sim.tick, l["traits"]["p"], l["traits"]["q"],
					l["traits"]["r"]] if not l.is_empty() else "LUCA at tick %d" % s.sim.tick
		_: state = "%s at tick %d" % [s.sim.outcome_name().capitalize(), s.sim.tick]
	return "%s — %s%s" % [head, state, "   (you are here)" if b["id"] == current_branch else ""]


func _tree_order() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var depth := {}
	var stack: Array[int] = [0]
	while not stack.is_empty():
		var id: int = stack.pop_back()
		var b: Dictionary = branches[id]
		depth[id] = 0 if b["parent"] < 0 else depth[b["parent"]] + 1
		out.append({"id": id, "depth": depth[id]})
		var kids: Array[int] = []
		for c in branches:
			if c["parent"] == id:
				kids.append(c["id"])
		kids.reverse()
		stack.append_array(kids)
	return out


func _show_multiverse() -> void:
	if session == null or branches.is_empty():
		return
	_mv_tree.clear()
	for row in _tree_order():
		var i := _mv_tree.add_item(_branch_line(branches[row["id"]], row["depth"]))
		_mv_tree.set_item_metadata(i, row["id"])
	_mv_snaps.clear()
	for t in session.snapshot_ticks:
		_mv_snaps.add_item("tick %d" % t)
	if session.snapshot_ticks.is_empty():
		_mv_snaps.add_item("No snapshots yet (one every %d ticks)." % session.snapshot_every)
		_mv_snaps.set_item_disabled(0, true)
	_mv_panel.visible = true
	paused = true


func _on_rewind() -> void:
	var sel := _mv_snaps.get_selected_items()
	if sel.is_empty() or session.snapshot_ticks.is_empty():
		_show_toast("Pick a snapshot tick first.")
		return
	var b: RefCounted = session.branch(sel[0])
	var id := branches.size()
	branches.append({"id": id, "parent": current_branch, "tick": b.branch_tick, "session": b})
	current_branch = id
	_mv_panel.visible = false
	_adopt_session(b)
	paused = true
	_show_toast("Branch %d: rewound to tick %d. The future is open again; Space to resume." % [id, b.branch_tick])


func _on_switch_branch() -> void:
	var sel := _mv_tree.get_selected_items()
	if sel.is_empty():
		return
	var id: int = _mv_tree.get_item_metadata(sel[0])
	current_branch = id
	_mv_panel.visible = false
	_adopt_session(branches[id]["session"])
	paused = true
	_show_toast("Switched to %s." % ("the original run" if id == 0 else "branch %d" % id))
