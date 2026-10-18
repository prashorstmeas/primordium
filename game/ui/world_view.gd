extends Control
## World view (MVP_SPEC §9, ARCHITECTURE §10): field overlay as a 64×64 texture drawn at 9 px per
## site with nearest filtering, cells as one MultiMeshInstance2D, brush and selection drawing.
## Reads Sim state only; input becomes signals that main.gd turns into events.

signal site_clicked(x: int, y: int, button: int)
signal brush_dragged(x: int, y: int)

const SITE_PX := 9
const OVERLAYS: PackedStringArray = ["pH", "H₂", "CO₂", "Heat", "Organics", "None"]
const FIELD_OF_OVERLAY := [2, 0, 1, 3, 4, -1]  # world.gd field index per overlay
const AMBER := Color(0.96, 0.66, 0.18)
const CYAN := Color(0.25, 0.85, 0.95)
const CLADE_COLOURS: Array[Color] = [Color(0.95, 0.35, 0.45), Color(0.55, 0.85, 0.35),
		Color(0.65, 0.5, 0.95), Color(1.0, 0.9, 0.3), Color(0.35, 0.6, 1.0), Color(1.0, 0.55, 0.85),
		Color(0.4, 0.95, 0.75), Color(0.95, 0.95, 0.95)]

var sim: RefCounted
var overlay := 0
var brush_radius := 2
var brush_visible := false
var selected: Dictionary = {}  # cell_id -> true
var clade_of_node: Dictionary = {}  # node id -> clade index (filled by main.gd)

var _tex_rect := TextureRect.new()
var _image: Image
var _texture: ImageTexture
var _bytes := PackedByteArray()
var _mm := MultiMesh.new()
var _mm_node := MultiMeshInstance2D.new()
var _drawn_tick := -1
var _drawn_overlay := -1
var _hover := Vector2i(-1, -1)
var _dragging := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tex_rect)
	var quad := QuadMesh.new()
	quad.size = Vector2(3, 3)
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_colors = true
	_mm.mesh = quad
	_mm_node.multimesh = _mm
	add_child(_mm_node)


func set_sim(s: RefCounted) -> void:
	sim = s
	var w: int = sim.world.w
	var h: int = sim.world.h
	custom_minimum_size = Vector2(w * SITE_PX, h * SITE_PX)
	size = custom_minimum_size
	_tex_rect.size = custom_minimum_size
	_image = Image.create_empty(w, h, false, Image.FORMAT_RGB8)
	_texture = ImageTexture.create_from_image(_image)
	_tex_rect.texture = _texture
	_bytes.resize(w * h * 3)
	_drawn_tick = -1
	selected.clear()


func refresh(force: bool = false) -> void:
	if sim == null:
		return
	if force or sim.tick != _drawn_tick or overlay != _drawn_overlay:
		_draw_overlay()
		_draw_cells()
		_drawn_tick = sim.tick
		_drawn_overlay = overlay
	queue_redraw()


func _draw_overlay() -> void:
	var fi: int = FIELD_OF_OVERLAY[overlay]
	var n: int = sim.world.n
	if fi < 0:
		_bytes.fill(18)
	else:
		var f: PackedFloat64Array = sim.world.F[fi]
		var hi := 1.0
		if fi == 0 or fi == 1 or fi == 4:  # H2, CO2, organics: scale to the current maximum
			hi = 1e-9
			for v in f:
				if v > hi:
					hi = v
		elif fi == 3:
			hi = float(sim.params.values["heat_cap"])
		for i in n:
			var t := clampf(f[i] / hi, 0.0, 1.0)
			var c := _ramp(fi, t)
			_bytes[3 * i] = int(c.r * 255.0)
			_bytes[3 * i + 1] = int(c.g * 255.0)
			_bytes[3 * i + 2] = int(c.b * 255.0)
	_image.set_data(sim.world.w, sim.world.h, false, Image.FORMAT_RGB8, _bytes)
	_texture.update(_image)


static func _ramp(fi: int, t: float) -> Color:
	var dark := Color(0.04, 0.06, 0.1)
	match fi:
		2: return dark.lerp(Color(0.2, 0.35, 0.75), t)  # alkalinity: pH 6 (dark) -> 10 (blue)
		0: return dark.lerp(Color(0.3, 0.75, 0.4), t)
		1: return dark.lerp(Color(0.55, 0.55, 0.6), t)
		3: return dark.lerp(Color(0.85, 0.3, 0.15), t)
		_: return dark.lerp(Color(0.6, 0.5, 0.25), t)


func _draw_cells() -> void:
	var c: RefCounted = sim.cells
	var n: int = c.size()
	_mm.instance_count = n
	for k in n:
		var cid: int = c.cell_id[k]
		var hsh := (cid * 2654435761) & 0xFFFFFFFF  # cosmetic jitter within the site
		var ox := 1 + (hsh % 7)
		var oy := 1 + ((hsh >> 3) % 7)
		var pos := Vector2(c.x[k] * SITE_PX + ox, c.y[k] * SITE_PX + oy)
		_mm.set_instance_transform_2d(k, Transform2D(0.0, pos))
		var col: Color
		var ci: int = clade_of_node.get(c.node[k], -1)
		if ci >= 0:
			col = CLADE_COLOURS[ci % CLADE_COLOURS.size()]
		else:
			# leaky (high p, low q) = amber; pumper (low p, high q) = cyan
			var t := clampf(0.5 + 0.5 * (c.q[k] - c.p[k]), 0.0, 1.0)
			col = AMBER.lerp(CYAN, t)
		if selected.has(cid):
			col = Color.WHITE
		_mm.set_instance_color(k, col)


func site_at(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / SITE_PX), floori(pos.y / SITE_PX))


## Living cells within the brush around site (x, y), as cell ids.
func cells_in_brush(x: int, y: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var c: RefCounted = sim.cells
	var r2 := brush_radius * brush_radius
	for k in c.size():
		var dx: int = c.x[k] - x
		var dy: int = c.y[k] - y
		if dx * dx + dy * dy <= r2:
			out.append(c.cell_id[k])
	return out


func _gui_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventMouseMotion:
		_hover = site_at(event.position)
		if _dragging:
			brush_dragged.emit(_hover.x, _hover.y)
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and brush_visible:
			brush_radius = mini(brush_radius + 1, 12)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and brush_visible:
			brush_radius = maxi(brush_radius - 1, 0)
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			var s := site_at(mb.position)
			_dragging = mb.button_index == MOUSE_BUTTON_LEFT
			site_clicked.emit(s.x, s.y, mb.button_index)
		queue_redraw()
	elif event is InputEventMouseButton and not event.pressed:
		_dragging = false


func _draw() -> void:
	if sim == null or _hover.x < 0:
		return
	var centre := Vector2(_hover) * SITE_PX + Vector2(SITE_PX, SITE_PX) * 0.5
	if brush_visible:
		draw_arc(centre, (brush_radius + 0.5) * SITE_PX, 0.0, TAU, 48, Color(1, 1, 1, 0.8), 1.0)
	else:
		draw_rect(Rect2(Vector2(_hover) * SITE_PX, Vector2(SITE_PX, SITE_PX)), Color(1, 1, 1, 0.6), false)
