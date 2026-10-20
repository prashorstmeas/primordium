extends Control
## The opening (M12, MVP_SPEC §14): a 3D fall from the cosmic web into a galaxy, a solar system and
## a young ocean planet in its habitable zone, ending at the sea floor where the run begins.
## UI only: its randomness is a RandomNumberGenerator seeded from the run seed, never the sim RNG,
## and nothing here touches a Session. Driven by its own clock (advance()), so tests can step it.

signal finished

const STAGES := [  # [length in seconds, caption]
	[11.0, "13.8 billion years ago, the universe began. Gravity has since gathered matter into a web of filaments around vast, empty voids."],
	[13.0, "One galaxy among billions, with about 100 billion stars. Far out on a spiral arm, some 26,000 light-years from the centre, an ordinary star forms."],
	[13.0, "Around it, planets. Only in a narrow band of distances, the habitable or \"Goldilocks\" zone, is it neither too hot nor too cold for liquid water."],
	[14.0, "About 4.2 billion years ago: a young ocean world. On its sea floor, warm alkaline water seeps from hydrothermal vents. LUCA, the last common ancestor of all life, may have begun in places like this."],
]
const FADE := 0.8  # seconds of fade from and to black at each stage boundary
const SHADERS := "res://ui/cosmos/"

var stage := 0
var t := 0.0  # seconds into the current stage
var done := false
var _fps_t := 0.0
var _print_fps := OS.get_cmdline_user_args().has("--fps")  # playtesting: print fps every 2 s
var rng := RandomNumberGenerator.new()

var _viewport := SubViewport.new()
var _camera := Camera3D.new()
var _worlds: Array[Node3D] = []
var _keys: Array = []  # per stage: [[fraction, position, look_at], ...]
var _fade := ColorRect.new()
var _caption := Label.new()
var _skip := Button.new()
var _orbiters: Array = []  # [node, radius, speed, phase] in the solar system
var _guides: Array = []  # [material, full alpha]: orbit lines and the habitable zone, faded on approach
var _water := ColorRect.new()  # underwater tint for the final descent
var _target_planet: Node3D
var _planet_seed := -1.0
var _sea_level := 0.66


func _init(seed_value: int = 1) -> void:
	rng.seed = hash("primordium-opening-%d" % seed_value)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport.own_world_3d = true
	box.add_child(_viewport)
	add_child(box)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.05, 0.06, 0.09)
	env.environment.glow_enabled = true
	env.environment.glow_intensity = 0.6
	env.environment.glow_bloom = 0.15
	_viewport.add_child(env)
	_camera.fov = 60.0
	_camera.near = 0.005
	_camera.far = 400.0
	_viewport.add_child(_camera)
	_worlds = [_build_universe(), _build_galaxy(), _build_system(), _build_planet()]
	for w in _worlds:
		_viewport.add_child(w)
	_water.color = Color(0.02, 0.1, 0.16, 0.0)
	_water.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_water.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_water)
	_fade.color = Color.BLACK
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_caption.offset_left = 160
	_caption.offset_right = -160
	_caption.offset_top = -120
	_caption.offset_bottom = -40
	_caption.add_theme_font_size_override("font_size", 20)
	_caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	add_child(_caption)
	_skip.text = "Skip (any key)"
	_skip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_skip.offset_left = -170
	_skip.offset_top = 16
	_skip.offset_right = -16
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.pressed.connect(skip)
	add_child(_skip)
	_show_stage(0)


func _process(delta: float) -> void:
	advance(delta)
	if _print_fps:
		_fps_t += delta
		if _fps_t >= 2.0:
			_fps_t = 0.0
			print("opening: stage %d, %d fps" % [stage, Engine.get_frames_per_second()])


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		skip()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		skip()
		get_viewport().set_input_as_handled()


## Total length in seconds.
static func length() -> float:
	var s := 0.0
	for st: Array in STAGES:
		s += float(st[0])
	return s


## Step the opening by dt seconds; emits `finished` once at the end.
func advance(dt: float) -> void:
	if done:
		return
	t += dt
	while t >= float(STAGES[stage][0]):
		t -= float(STAGES[stage][0])
		if stage + 1 >= STAGES.size():
			_finish()
			return
		_show_stage(stage + 1)
	_update()


func skip() -> void:
	_finish()


func _finish() -> void:
	if done:
		return
	done = true
	finished.emit()


func _show_stage(i: int) -> void:
	stage = i
	for k in _worlds.size():
		_worlds[k].visible = k == i
	_caption.text = STAGES[i][1]
	_update()


func _update() -> void:
	var length_s: float = STAGES[stage][0]
	var f := clampf(t / length_s, 0.0, 1.0)
	var a := 0.0
	if t < FADE:
		a = 1.0 - t / FADE
	elif t > length_s - FADE:
		a = (t - (length_s - FADE)) / FADE
	_fade.color.a = clampf(a, 0.0, 1.0)
	_caption.modulate.a = clampf(minf(t - 0.6, length_s - 0.4 - t), 0.0, 1.0)
	if stage == 2:
		var keep := 1.0 - smoothstep(0.5, 0.8, f)
		for g: Array in _guides:
			(g[0] as StandardMaterial3D).albedo_color.a = float(g[1]) * keep
		for o: Array in _orbiters:
			var ang: float = o[3] + o[2] * t
			(o[0] as Node3D).position = Vector3(cos(ang), 0, sin(ang)) * float(o[1])
	_water.color.a = smoothstep(0.84, 0.97, f) * 0.9 if stage == 3 else 0.0
	_place_camera(f)


## Camera along the stage's keyframes, eased between them. The solar-system keys are relative to the
## target planet once the camera starts following it.
func _place_camera(f: float) -> void:
	var keys: Array = _keys[stage]
	var j := 0
	while j < keys.size() - 2 and f > float(keys[j + 1][0]):
		j += 1
	var k0: Array = keys[j]
	var k1: Array = keys[j + 1]
	var u := clampf((f - float(k0[0])) / maxf(float(k1[0]) - float(k0[0]), 0.0001), 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var pos: Vector3 = (k0[1] as Vector3).lerp(k1[1], u)
	var look: Vector3 = (k0[2] as Vector3).lerp(k1[2], u)
	if stage == 2:
		var follow := smoothstep(0.45, 0.8, f)
		var tp := _target_planet.position
		pos = pos.lerp(tp + (k1[1] as Vector3), follow if j >= 1 else 0.0)
		look = look.lerp(tp, follow)
	_camera.position = pos
	if not pos.is_equal_approx(look):
		_camera.look_at(look, Vector3.UP)


# --- building the four shots --------------------------------------------------------------

func _gauss() -> float:
	return rng.randfn(0.0, 1.0)


func _shader(name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADERS + name + ".gdshader")
	return m


## Additive billboard points from parallel arrays (position, colour, size), one MultiMesh.
func _points(pos: PackedVector3Array, col: PackedColorArray, size: PackedFloat32Array, brightness := 1.0,
		near_fade := 0.0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = pos.size()
	var buf := PackedFloat32Array()
	buf.resize(pos.size() * 16)
	for i in pos.size():
		var s: float = size[i]
		var p: Vector3 = pos[i]
		var c: Color = col[i]
		var o := i * 16
		buf[o] = s
		buf[o + 3] = p.x
		buf[o + 5] = s
		buf[o + 7] = p.y
		buf[o + 10] = s
		buf[o + 11] = p.z
		buf[o + 12] = c.r
		buf[o + 13] = c.g
		buf[o + 14] = c.b
		buf[o + 15] = c.a
	mm.buffer = buf
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	var mat := _shader("points")
	mat.set_shader_parameter("brightness", brightness)
	mat.set_shader_parameter("near_fade", near_fade)
	inst.material_override = mat
	inst.extra_cull_margin = 16384.0  # billboards move outside the mesh AABB
	return inst


## A distant star field around the origin (for the system and planet shots).
func _starfield(n: int, radius: float) -> MultiMeshInstance3D:
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var size := PackedFloat32Array()
	for i in n:
		pos.append(Vector3(_gauss(), _gauss(), _gauss()).normalized() * radius)
		var w := rng.randf()
		col.append(Color(0.75 + 0.25 * w, 0.8 + 0.15 * w, 1.0, 0.25 + 0.6 * rng.randf() ** 3))
		size.append(radius * (0.004 + 0.006 * rng.randf()))
	return _points(pos, col, size)


## Universe: nodes (galaxy clusters) joined to their nearest neighbours by filaments of faint points.
func _build_universe() -> Node3D:
	var root := Node3D.new()
	var nodes := PackedVector3Array()
	for i in 70:
		nodes.append(Vector3(rng.randf_range(-12, 12), rng.randf_range(-7, 7), rng.randf_range(-12, 12)))
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var size := PackedFloat32Array()
	for i in nodes.size():
		var near: Array = []
		for j in nodes.size():
			if j != i:
				near.append([nodes[i].distance_squared_to(nodes[j]), j])
		near.sort()
		for n in 3:
			var j: int = near[n][1]
			if j < i and n < 2:
				continue  # each pair once (mostly)
			var a := nodes[i]
			var b := nodes[j]
			for k in 260:
				var u := rng.randf()
				var w := 0.07 + 0.1 * sin(u * PI)
				pos.append(a.lerp(b, u) + Vector3(_gauss(), _gauss(), _gauss()) * w)
				col.append(Color(0.55, 0.6, 1.0, 0.18 + 0.2 * rng.randf()))
				size.append(0.05 + 0.05 * rng.randf())
		for k in 320:  # the cluster itself
			pos.append(nodes[i] + Vector3(_gauss(), _gauss(), _gauss()) * 0.22)
			col.append(Color(1.0, 0.85, 0.75, 0.35 + 0.4 * rng.randf()))
			size.append(0.05 + 0.07 * rng.randf())
	root.add_child(_points(pos, col, size, 1.2, 1.2))
	var target := nodes[0]
	_keys.append([[0.0, target + Vector3(16, 9, 22), target], [0.6, target + Vector3(5, 2.5, 7), target],
			[1.0, target + Vector3(0.7, 0.25, 0.9), target]])
	return root


## Galaxy: two-armed logarithmic spiral of young blue stars over an older, warmer disc and bulge.
func _build_galaxy() -> Node3D:
	var root := Node3D.new()
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var size := PackedFloat32Array()
	var arms := 2 + int(rng.randi() % 2) * 2
	var pitch := deg_to_rad(rng.randf_range(22.0, 28.0))
	for i in 34000:
		var r := clampf(0.12 + -log(maxf(rng.randf(), 0.0001)) * 0.3, 0.12, 1.4)
		var arm := float(rng.randi() % arms) * TAU / arms
		var theta := arm + log(r / 0.12) / tan(pitch)
		theta += _gauss() * (0.18 + 0.12 * r)
		var h := _gauss() * 0.025 * (1.2 - minf(r, 1.0))
		pos.append(Vector3(cos(theta) * r, h, sin(theta) * r) + Vector3(_gauss(), 0, _gauss()) * 0.02)
		var young := rng.randf() < 0.55
		if young:
			col.append(Color(0.6, 0.75, 1.0, 0.35 + 0.4 * rng.randf()))
		elif rng.randf() < 0.04:
			col.append(Color(1.0, 0.45, 0.6, 0.6))  # star-forming regions
		else:
			col.append(Color(1.0, 0.85, 0.65, 0.25 + 0.3 * rng.randf()))
		size.append(0.006 + 0.01 * rng.randf())
	for i in 5000:  # bulge: old, warm stars
		var p := Vector3(_gauss(), _gauss() * 0.6, _gauss()) * 0.1
		pos.append(p)
		col.append(Color(1.0, 0.78, 0.5, 0.12 + 0.2 * rng.randf()))
		size.append(0.008 + 0.012 * rng.randf())
	root.add_child(_points(pos, col, size, 1.0, 0.12))
	# The star the camera dives to: on an outer arm, flagged with a small bright point.
	var r_sun := 0.68
	var theta_sun := log(r_sun / 0.12) / tan(pitch)
	var sun := Vector3(cos(theta_sun) * r_sun, 0.0, sin(theta_sun) * r_sun)
	root.add_child(_points(PackedVector3Array([sun]), PackedColorArray([Color(1.0, 0.95, 0.75, 1.0)]),
			PackedFloat32Array([0.03])))
	_keys.append([[0.0, Vector3(0.2, 2.2, 2.4), Vector3.ZERO], [0.55, Vector3(0.9, 0.7, 1.3), sun * 0.5],
			[1.0, sun + Vector3(0.05, 0.03, 0.08), sun]])
	return root


## Solar system: star, orbits, planets, and the habitable zone as a translucent green ring.
func _build_system() -> Node3D:
	var root := Node3D.new()
	root.add_child(_starfield(2500, 120.0))
	var star := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	star.mesh = sm
	star.material_override = _shader("star")
	root.add_child(star)
	root.add_child(_points(PackedVector3Array([Vector3.ZERO]), PackedColorArray([Color(1.0, 0.7, 0.35, 0.7)]),
			PackedFloat32Array([3.0])))
	var light := OmniLight3D.new()
	light.omni_range = 60.0
	light.light_energy = 3.0
	light.omni_attenuation = 0.4
	light.light_color = Color(1.0, 0.85, 0.7)
	root.add_child(light)
	var hz := MeshInstance3D.new()
	hz.mesh = _ring(1.55, 2.55, 128)
	var hz_mat := StandardMaterial3D.new()
	hz_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hz_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hz_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hz_mat.albedo_color = Color(0.2, 1.0, 0.45, 0.16)
	hz.material_override = hz_mat
	_guides.append([hz_mat, 0.16])
	root.add_child(hz)
	var specs := [  # [orbit radius, planet radius, colour]; index 2 is the ocean world
		[0.85, 0.05, Color(0.55, 0.5, 0.45)], [1.3, 0.08, Color(0.85, 0.7, 0.45)],
		[2.0, 0.09, Color(0.2, 0.45, 0.8)], [2.9, 0.06, Color(0.75, 0.35, 0.2)],
		[4.6, 0.26, Color(0.8, 0.7, 0.55)], [6.6, 0.21, Color(0.85, 0.8, 0.6)],
	]
	for i in specs.size():
		var s: Array = specs[i]
		var orbit := MeshInstance3D.new()
		orbit.mesh = _circle(float(s[0]), 160)
		var om := StandardMaterial3D.new()
		om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		om.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		om.albedo_color = Color(0.6, 0.7, 1.0, 0.2)
		orbit.material_override = om
		_guides.append([om, 0.2])
		root.add_child(orbit)
		var pl := MeshInstance3D.new()
		var pm := SphereMesh.new()
		pm.radius = float(s[1])
		pm.height = float(s[1]) * 2.0
		pl.mesh = pm
		if i == 2:  # the same ocean world as the last shot, seen from afar
			pl.material_override = _planet_material()
		else:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = s[2]
			mat.roughness = 0.8
			pl.material_override = mat
		root.add_child(pl)
		var speed := 0.35 / pow(float(s[0]), 1.5)  # Kepler: slower further out
		_orbiters.append([pl, float(s[0]), speed, rng.randf() * TAU])
		if i == 2:
			_target_planet = pl
	_keys.append([[0.0, Vector3(0.0, 7.5, 8.5), Vector3.ZERO], [0.45, Vector3(1.5, 2.2, 4.0), Vector3.ZERO],
			[1.0, Vector3(0.3, 0.12, 0.42), Vector3.ZERO]])
	return root


## The planet, about 4.2 billion years ago: ocean, islands, clouds, atmosphere, a close young Moon.
func _build_planet() -> Node3D:
	var root := Node3D.new()
	root.add_child(_starfield(2500, 120.0))
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.86, 0.72)  # a young Sun: about 70% as bright, a little redder
	sun.light_energy = 1.2
	root.add_child(sun)
	sun.look_at_from_position(Vector3(-3.0, 2.0, 4.0), Vector3.ZERO)
	var surface := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 128
	sm.rings = 64
	surface.mesh = sm  # radius 0.5
	surface.material_override = _planet_material()
	surface.scale = Vector3.ONE * 2.0  # radius 1
	root.add_child(surface)
	var clouds := MeshInstance3D.new()
	clouds.mesh = sm
	var cmat := _shader("clouds")
	cmat.set_shader_parameter("seed", _planet_seed + 7.0)
	clouds.material_override = cmat
	clouds.scale = Vector3.ONE * 2.03
	root.add_child(clouds)
	var atmo := MeshInstance3D.new()
	atmo.mesh = sm
	atmo.material_override = _shader("atmosphere")
	atmo.scale = Vector3.ONE * 2.12
	root.add_child(atmo)
	var moon := MeshInstance3D.new()
	var mm := SphereMesh.new()
	mm.radius = 0.27
	mm.height = 0.54
	moon.mesh = mm
	var mmat := StandardMaterial3D.new()
	mmat.albedo_color = Color(0.5, 0.48, 0.46)
	mmat.roughness = 1.0
	moon.material_override = mmat
	moon.position = Vector3(-4.2, 1.1, -5.5)
	root.add_child(moon)
	var spot := Vector3(-0.25, 0.3, 1.0).normalized()  # the vent's ocean, on the lit side
	_keys.append([[0.0, Vector3(-0.6, 0.8, 5.2), Vector3.ZERO], [0.55, spot * 2.4 + Vector3(0, 0.3, 0), Vector3.ZERO],
			[0.88, spot * 1.12, spot], [1.0, spot * 1.005, spot * 0.9]])
	return root


## The ocean world's surface (shared by the system and planet shots). Mostly ocean: the early Earth
## had little exposed crust.
func _planet_material() -> ShaderMaterial:
	if _planet_seed < 0.0:
		_planet_seed = rng.randf_range(0.0, 100.0)
		_sea_level = rng.randf_range(0.64, 0.68)
	var m := _shader("planet")
	m.set_shader_parameter("seed", _planet_seed)
	m.set_shader_parameter("sea_level", _sea_level)
	return m


static func _circle(r: float, n: int) -> ArrayMesh:
	var v := PackedVector3Array()
	for i in n + 1:
		var a := TAU * i / n
		v.append(Vector3(cos(a) * r, 0, sin(a) * r))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	return m


static func _ring(r0: float, r1: float, n: int) -> ArrayMesh:
	var v := PackedVector3Array()
	for i in n + 1:
		var a := TAU * i / n
		var d := Vector3(cos(a), 0, sin(a))
		v.append(d * r0)
		v.append(d * r1)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	return m
