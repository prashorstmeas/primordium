extends RefCounted
## Player events, validation and cooldowns (SIM_MODEL §14, ARCHITECTURE §6-7). Port of events.py.
## Events are Dictionaries as in the save file: {"t", "type", ...payload}. apply_event returns
## [accepted: bool, reason: String]. No event consumes RNG draws.

const SHELTER := "SHELTER"
const RELOCATE := "RELOCATE"
const STRESS := "STRESS"
const NAME_CLADE := "NAME_CLADE"
const EVENT_TYPES: PackedStringArray = [SHELTER, RELOCATE, STRESS, NAME_CLADE]
const COOLDOWN_TYPES: PackedStringArray = [SHELTER, RELOCATE, STRESS]  # canonical state-byte order
const NAME_MAX_CHARS := 24
const BAD := -9223372036854775807 - 1  # sentinel for "not an integer"

## ARCHITECTURE §7: all (dx, dy) with |dx|, |dy| <= 3, sorted by (dx*dx + dy*dy, dy, dx).
static var RELOCATE_OFFSETS: Array[PackedInt64Array] = _make_offsets()


static func _make_offsets() -> Array[PackedInt64Array]:
	var out: Array[PackedInt64Array] = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			out.append(PackedInt64Array([dx, dy]))
	out.sort_custom(func(a: PackedInt64Array, b: PackedInt64Array) -> bool:
		var ka := a[0] * a[0] + a[1] * a[1]
		var kb := b[0] * b[0] + b[1] * b[1]
		if ka != kb:
			return ka < kb
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[0] < b[0])
	return out


## An int, or an integral float (JSON numbers arrive as floats); bools and anything else -> BAD.
static func _int(val: Variant) -> int:
	if typeof(val) == TYPE_INT:
		return val
	if typeof(val) == TYPE_FLOAT and is_finite(val) and val == floorf(val):
		return int(val)
	return BAD


static func _ids(evt: Dictionary) -> Variant:
	var raw: Variant = evt.get("cell_ids")
	if not raw is Array:
		return null
	var out := PackedInt64Array()
	for val: Variant in raw:
		var i := _int(val)
		if i == BAD:
			return null
		out.append(i)
	return out


static func _unique_sorted(ids: PackedInt64Array) -> PackedInt64Array:
	var s := ids.duplicate()
	s.sort()
	var out := PackedInt64Array()
	for i in s.size():
		if i == 0 or s[i] != s[i - 1]:
			out.append(s[i])
	return out


## Living listed cells as list positions, ascending cell_id, without duplicates.
static func valid_cells(sim: RefCounted, ids: PackedInt64Array) -> PackedInt64Array:
	var pos: Dictionary = sim.cell_positions()
	var out := PackedInt64Array()
	for cid in _unique_sorted(ids):
		if pos.has(cid):
			out.append(pos[cid])
	return out


static func apply_event(sim: RefCounted, evt: Dictionary) -> Array:
	var t: int = sim.tick
	var K: Dictionary = sim.params.values
	var kind: Variant = evt.get("type")
	if not (kind is String and EVENT_TYPES.has(kind)):
		return [false, "unknown type"]
	if COOLDOWN_TYPES.has(kind) and t < int(sim.cooldown_ready[kind]):
		return [false, "cooldown"]
	var cells: RefCounted = sim.cells

	if kind == SHELTER:
		var ids: Variant = _ids(evt)
		if ids == null:
			return [false, "bad payload"]
		var ks := valid_cells(sim, ids)
		if ks.is_empty():
			return [false, "no living cells"]
		for k in ks:
			cells.shelter_until[k] = t + int(K["shelter_duration"])
		sim.cooldown_ready[SHELTER] = t + int(K["shelter_cooldown"])
		return [true, ""]

	if kind == RELOCATE:
		var ids: Variant = _ids(evt)
		var x := _int(evt.get("x"))
		var y := _int(evt.get("y"))
		if ids == null or x == BAD or y == BAD:
			return [false, "bad payload"]
		if _unique_sorted(ids).size() > int(K["relocate_max"]):
			return [false, "too many cells"]
		var gw: int = K["grid_w"]
		var gh: int = K["grid_h"]
		if not (0 <= x and x < gw and 0 <= y and y < gh):
			return [false, "target out of bounds"]
		var ks := valid_cells(sim, ids)
		if ks.is_empty():
			return [false, "no living cells"]
		var kps: int = K["k_per_site"]
		var placed := 0
		var o := 0
		var no := RELOCATE_OFFSETS.size()
		var tx := 0
		var ty := 0
		for k in ks:
			while o < no:
				tx = x + RELOCATE_OFFSETS[o][0]
				ty = y + RELOCATE_OFFSETS[o][1]
				if 0 <= tx and tx < gw and 0 <= ty and ty < gh and placed < kps:
					break
				o += 1
				placed = 0
			if o == no:
				break  # only near a corner with large k: the rest stay where they are
			cells.x[k] = tx
			cells.y[k] = ty
			placed += 1
		sim.cooldown_ready[RELOCATE] = t + int(K["relocate_cooldown"])
		return [true, ""]

	if kind == STRESS:
		var x := _int(evt.get("x"))
		var y := _int(evt.get("y"))
		if x == BAD or y == BAD:
			return [false, "bad payload"]
		sim.world.zones.append(PackedInt64Array([x, y, t + int(K["stress_duration"])]))
		sim.cooldown_ready[STRESS] = t + int(K["stress_cooldown"])
		return [true, ""]

	# NAME_CLADE
	var ids: Variant = _ids(evt)
	var name: Variant = evt.get("name")
	if ids == null or not name is String:
		return [false, "bad payload"]
	if not (1 <= name.length() and name.length() <= NAME_MAX_CHARS):
		return [false, "bad name length"]
	if sim.phylo.names.size() >= int(K["max_named_clades"]):
		return [false, "name cap reached"]
	var ks := valid_cells(sim, ids)
	if ks.is_empty():
		return [false, "no living cells"]
	var nodes := PackedInt64Array()
	for k in ks:
		nodes.append(cells.node[k])
	sim.phylo.names[sim.phylo.mrca(nodes)] = name
	return [true, ""]
