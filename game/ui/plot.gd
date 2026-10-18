extends Control
## Mini time-series plot (MVP_SPEC §9) and the ending-card run graph: population (left scale)
## and mean p / mean q (right scale, 0-1) from the stats history; optional twin population.

const POP := Color(0.85, 0.85, 0.9)
const P_COL := Color(0.96, 0.66, 0.18)
const Q_COL := Color(0.25, 0.85, 0.95)
const TWIN := Color(0.85, 0.85, 0.9, 0.35)

var rows: Array = []  # stats rows (Dictionaries)
var twin_rows: Array = []
var stage_ticks := PackedInt64Array()  # vertical guides
var max_tick := 0


func set_data(r: Array, twin: Array = [], guides: PackedInt64Array = PackedInt64Array()) -> void:
	rows = r
	twin_rows = twin
	stage_ticks = guides
	max_tick = 0
	for src: Array in [rows, twin_rows]:
		if not src.is_empty():
			max_tick = maxi(max_tick, int(src[-1]["tick"]))
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.07, 0.08, 0.11))
	if rows.is_empty() or max_tick <= 0:
		return
	var max_pop := 1.0
	for src: Array in [rows, twin_rows]:
		for row: Dictionary in src:
			max_pop = maxf(max_pop, float(row["pop"]))
	for t in stage_ticks:
		if t < max_tick:
			var x := size.x * t / max_tick
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.15), 1.0)
	if not twin_rows.is_empty():
		_series(twin_rows, "pop", max_pop, TWIN)
	_series(rows, "pop", max_pop, POP)
	_series(rows, "mean_p", 1.0, P_COL)
	_series(rows, "mean_q", 1.0, Q_COL)


func _series(src: Array, key: String, top: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var step := maxi(1, src.size() / 400)  # at most ~400 points
	for i in range(0, src.size(), step):
		var row: Dictionary = src[i]
		pts.append(Vector2(size.x * float(row["tick"]) / max_tick,
				size.y - 2.0 - (size.y - 4.0) * float(row[key]) / top))
	if pts.size() >= 2:
		draw_polyline(pts, col, 1.5)
