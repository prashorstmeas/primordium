extends VBoxContainer
## Right-hand panel (MVP_SPEC §9): stage banner + vent gauge, stats, LUCA checklist, action
## buttons with cooldown bars, mini plot, inspect readout. Reads Sim state only.

signal action_pressed(kind: String)

const Plot := preload("res://ui/plot.gd")
const World := preload("res://sim/world.gd")
const STAGE_NAMES: PackedStringArray = ["", "Stage 1 · Warm vent", "Stage 2 · Flicker", "Stage 3 · Waning"]
const ACTIONS: PackedStringArray = ["SHELTER", "RELOCATE", "STRESS", "NAME_CLADE"]
const ACTION_LABELS := {"SHELTER": "Shelter [S]", "RELOCATE": "Relocate [R]", "STRESS": "Heat stress [H]",
		"NAME_CLADE": "Name clade [N]"}
const COOLDOWN_KEY := {"SHELTER": "shelter_cooldown", "RELOCATE": "relocate_cooldown",
		"STRESS": "stress_cooldown"}

var session: RefCounted
var banner := Label.new()
var vent_bar := ProgressBar.new()
var stats := Label.new()
var checklist := Label.new()
var speed_label := Label.new()
var mode_label := Label.new()
var inspect := Label.new()
var plot: Plot = Plot.new()
var buttons := {}
var cooldown_bars := {}


func _init() -> void:
	add_theme_constant_override("separation", 6)
	banner.add_theme_font_size_override("font_size", 20)
	add_child(banner)
	var vent_row := HBoxContainer.new()
	var vl := Label.new()
	vl.text = "Vent"
	vent_row.add_child(vl)
	vent_bar.max_value = 1.0
	vent_bar.step = 0.0
	vent_bar.show_percentage = false
	vent_bar.custom_minimum_size = Vector2(220, 14)
	vent_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vent_row.add_child(vent_bar)
	vent_row.add_child(speed_label)
	add_child(vent_row)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	stats.custom_minimum_size = Vector2(300, 0)
	cols.add_child(stats)
	cols.add_child(checklist)
	add_child(cols)
	var grid := GridContainer.new()
	grid.columns = 4
	for kind in ACTIONS:
		var box := VBoxContainer.new()
		var b := Button.new()
		b.text = ACTION_LABELS[kind]
		b.custom_minimum_size = Vector2(150, 30)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: action_pressed.emit(kind))
		box.add_child(b)
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(150, 5)
		box.add_child(bar)
		grid.add_child(box)
		buttons[kind] = b
		cooldown_bars[kind] = bar
	add_child(grid)
	add_child(mode_label)
	plot.custom_minimum_size = Vector2(660, 120)
	add_child(plot)
	inspect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspect.custom_minimum_size = Vector2(660, 0)
	add_child(inspect)


func set_session(s: RefCounted) -> void:
	session = s
	inspect.text = ""
	for kind: String in buttons:
		buttons[kind].disabled = session.disabled.has(kind)
		buttons[kind].tooltip_text = "Disabled by a mutator" if session.disabled.has(kind) else ""


func refresh(speed_text: String, mode_text: String) -> void:
	if session == null:
		return
	var sim: RefCounted = session.sim
	var K: Dictionary = sim.params.values
	var t: int = sim.tick
	banner.text = STAGE_NAMES[World.stage(K, t)]
	vent_bar.value = World.vent_strength(K, t)
	speed_label.text = speed_text
	mode_label.text = mode_text
	var row: Dictionary = sim.stats_history[-1] if not sim.stats_history.is_empty() else {}
	var n: int = sim.cells.size()
	stats.text = "Tick %d   Cells %d\n" % [t, n]
	if not row.is_empty() and n > 0:
		stats.text += ("Median generation %d\nMean p %.2f  q %.2f  r %.2f\nMean L %.1f  functional %.2f"
				% [int(row["median_gen"]), row["mean_p"], row["mean_q"], row["mean_r"], row["mean_L"],
					row["mean_func_frac"]])
	checklist.text = _checklist(K, row, n)
	for kind: String in COOLDOWN_KEY:
		var ready_at: int = sim.cooldown_ready[kind]
		var cd: int = K[COOLDOWN_KEY[kind]]
		cooldown_bars[kind].value = 1.0 - clampf(float(ready_at - t) / cd, 0.0, 1.0)
	cooldown_bars["NAME_CLADE"].value = 1.0 - float(sim.phylo.names.size()) / int(K["max_named_clades"])
	var guides := PackedInt64Array([K["stage1_end"], K["stage2_end"], int(K["stage2_end"]) + int(K["wane_ticks"])])
	plot.set_data(sim.stats_history, [], guides)


static func _checklist(K: Dictionary, row: Dictionary, n: int) -> String:
	var vent_off: bool = not row.is_empty() and float(row["vent"]) == 0.0
	var lines := PackedStringArray(["LUCA checklist" + ("" if vent_off else " (after vent off)")])
	var ok := func(cond: bool) -> String: return "✓" if cond else "·"
	if row.is_empty() or n == 0:
		return "\n".join(lines)
	lines.append("%s cells ≥ %d" % [ok.call(n >= int(K["min_pop"])), K["min_pop"]])
	lines.append("%s median p ≤ %.2f" % [ok.call(float(row["median_p"]) <= K["max_p"]), K["max_p"]])
	lines.append("%s median q ≥ %.2f" % [ok.call(float(row["median_q"]) >= K["min_q"]), K["min_q"]])
	lines.append("%s median L ≥ %d" % [ok.call(float(row["median_L"]) >= K["min_L"]), K["min_L"]])
	lines.append("%s functional ≥ %.2f" % [ok.call(float(row["mean_func_frac"]) >= K["min_func_frac"]),
			K["min_func_frac"]])
	if float(row["streak_gens"]) > 0.0:
		lines.append("Streak %d / %d generations" % [int(row["streak_gens"]), K["luca_generations"]])
	return "\n".join(lines)


func show_cell(k: int) -> void:
	var c: RefCounted = session.sim.cells
	if k < 0 or k >= c.size():
		inspect.text = ""
		return
	var L: int = c.L[k]
	var nf := preload("res://sim/cells.gd").popcount(c.loci[k])
	inspect.text = ("Cell %d at (%d, %d), generation %d\np %.2f  q %.2f  h %.2f  r %.2f  s %.2f  m %.2f\n"
			+ "energy %.3f  mass %.3f  L %d  functional %.2f%s") % [c.cell_id[k], c.x[k], c.y[k], c.gen[k],
			c.p[k], c.q[k], c.h[k], c.r[k], c.s[k], c.m[k], c.energy[k], c.mass[k], L, float(nf) / L,
			"  (sheltered)" if session.sim.tick < c.shelter_until[k] else ""]
