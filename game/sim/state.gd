extends RefCounted
## Canonical state bytes, state_hash and JSON dump (ARCHITECTURE §4.3), plus float codecs (§4.2).
## Port of sim/src/primordium_sim/state.py.


static func f64_to_hex(x: float) -> String:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_double(0, x)
	return b.hex_encode()


static func hex_to_f64(s: String) -> float:
	return s.hex_decode().decode_double(0)


static func arr_to_b64(a: PackedFloat64Array) -> String:
	return Marshalls.raw_to_base64(a.to_byte_array())


static func b64_to_arr(s: String) -> PackedFloat64Array:
	return Marshalls.base64_to_raw(s).to_float64_array()


static func _i64(buf: PackedByteArray, v: int) -> void:
	var o := buf.size()
	buf.resize(o + 8)
	buf.encode_s64(o, v)


static func _f64(buf: PackedByteArray, v: float) -> void:
	var o := buf.size()
	buf.resize(o + 8)
	buf.encode_double(o, v)


## Canonical little-endian state bytes (ARCHITECTURE §4.3).
static func state_bytes(sim: RefCounted) -> PackedByteArray:
	var c: RefCounted = sim.cells
	var n: int = c.size()
	var buf := PackedByteArray()
	_i64(buf, sim.tick)
	for f: PackedFloat64Array in sim.world.F:
		buf.append_array(f.to_byte_array())  # native order; little-endian on every target
	_i64(buf, n)
	var cell := PackedByteArray()
	cell.resize(128)
	for k in n:
		cell.encode_s64(0, c.cell_id[k])
		cell.encode_s64(8, c.node[k])
		cell.encode_s64(16, c.x[k])
		cell.encode_s64(24, c.y[k])
		cell.encode_s64(32, c.L[k])
		cell.encode_s64(40, c.loci[k])
		cell.encode_s64(48, c.gen[k])
		cell.encode_s64(56, c.shelter_until[k])
		cell.encode_double(64, c.energy[k])
		cell.encode_double(72, c.mass[k])
		cell.encode_double(80, c.p[k])
		cell.encode_double(88, c.q[k])
		cell.encode_double(96, c.h[k])
		cell.encode_double(104, c.r[k])
		cell.encode_double(112, c.s[k])
		cell.encode_double(120, c.m[k])
		buf.append_array(cell)
	var rs: PackedInt64Array = sim.rng.get_state()
	var o := buf.size()
	buf.resize(o + 16)
	for i in 4:
		buf.encode_u32(o + 4 * i, rs[i])
	_i64(buf, sim.next_cell_id)
	_i64(buf, sim.phylo.next_id)
	_i64(buf, sim.phylo.names.size())
	_i64(buf, sim.streak_start)
	_i64(buf, sim.err_cat_count)
	_i64(buf, sim.outcome)
	for kind: String in ["SHELTER", "RELOCATE", "STRESS"]:  # events.gd COOLDOWN_TYPES
		_i64(buf, sim.cooldown_ready[kind])
	var zones: Array[PackedInt64Array] = sim.world.zones
	_i64(buf, zones.size())
	for z in zones:
		_i64(buf, z[0])
		_i64(buf, z[1])
		_i64(buf, z[2])
	return buf


static func state_hash(sim: RefCounted) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(state_bytes(sim))
	return ctx.finish().hex_encode()


## Everything in state_bytes as JSON, floats hex/base64 encoded (§4.2), for diff_state.py.
static func dump_state(sim: RefCounted) -> Dictionary:
	var c: RefCounted = sim.cells
	var fields := {}
	var names: PackedStringArray = ["H2", "CO2", "ALK", "HEAT", "ORG"]
	for k in 5:
		fields[names[k]] = arr_to_b64(sim.world.F[k])
	var cells := {}
	for col: String in ["cell_id", "node", "x", "y", "L", "loci", "gen", "shelter_until"]:
		cells[col] = Array(c.get(col))
	for col: String in ["energy", "mass", "p", "q", "h", "r", "s", "m"]:
		cells[col] = arr_to_b64(c.get(col))
	var zones := []
	for z: PackedInt64Array in sim.world.zones:
		zones.append(Array(z))
	return {
		"format": 1,
		"seed": sim.run_seed,
		"tick": sim.tick,
		"fields": fields,
		"cells": cells,
		"rng": Array(sim.rng.get_state()),
		"next_cell_id": sim.next_cell_id,
		"next_node_id": sim.phylo.next_id,
		"named_count": sim.phylo.names.size(),
		"streak_start": sim.streak_start,
		"err_cat_count": sim.err_cat_count,
		"outcome": sim.outcome,
		"cooldown_ready": [sim.cooldown_ready["SHELTER"], sim.cooldown_ready["RELOCATE"],
				sim.cooldown_ready["STRESS"]],
		"zones": zones,
		"state_hash": state_hash(sim),
	}
