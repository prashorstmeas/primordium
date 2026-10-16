extends "res://tests/base_test.gd"
## Bit-exact RNG and float-codec parity against golden/rng.json and golden/floats.json.

const Rng = preload("res://sim/rng.gd")
const State = preload("res://sim/state.gd")


func _golden(name: String) -> Dictionary:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/golden/" + name))
	check(doc is Dictionary, "golden/%s missing; run make golden" % name)
	return doc if doc is Dictionary else {}


func _ints(a: Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for v in a:
		out.append(int(v))
	return out


func test_rng_streams_match_python() -> void:
	var g := _golden("rng.json")
	if g.is_empty():
		return
	check_eq(g["seeds"].size(), 4, "seed count")
	for entry in g["seeds"]:
		var s := int(entry["seed"])
		var r = Rng.new(s)
		check_eq(r.get_state(), _ints(entry["state0"]), "seed %d initial state" % s)
		var expected := _ints(entry["next_u32"])
		var got := PackedInt64Array()
		for i in expected.size():
			got.append(r.next_u32())
		check_eq(expected.size(), 1000, "seed %d output count" % s)
		if got != expected:
			for i in expected.size():
				if got[i] != expected[i]:
					check(false, "seed %d next_u32[%d]: expected %d got %d" % [s, i, expected[i], got[i]])
					break
		r = Rng.new(s)
		for i in entry["uniform"].size():
			if not check_eq(State.f64_to_hex(r.uniform()), String(entry["uniform"][i]), "seed %d uniform[%d]" % [s, i]):
				break
		r = Rng.new(s)
		for i in entry["irwin_hall"].size():
			if not check_eq(State.f64_to_hex(r.irwin_hall()), String(entry["irwin_hall"][i]), "seed %d irwin_hall[%d]" % [s, i]):
				break
		r = Rng.new(s)
		for i in entry["randint"].size():
			var pair: Array = entry["randint"][i]
			if not check_eq(r.randint(int(pair[0])), int(pair[1]), "seed %d randint[%d] n=%d" % [s, i, int(pair[0])]):
				break
		check_eq(r.get_state(), _ints(entry["state_end"]), "seed %d final state" % s)


func test_rng_seeded_state_is_masked_and_nonzero() -> void:
	for s in [0, 1, 42, 123456789, 0x9E3779B9]:
		var st: PackedInt64Array = Rng.new(s).get_state()
		var any_set := false
		for v in st:
			check(v >= 0 and v <= Rng.M, "seed %d state word %d out of u32 range" % [s, v])
			any_set = any_set or v != 0
		check(any_set, "seed %d gave an all-zero state" % s)


func test_rng_get_set_state() -> void:
	var r = Rng.new(42)
	for i in 10:
		r.next_u32()
	var st: PackedInt64Array = r.get_state()
	var expect := PackedInt64Array()
	for i in 50:
		expect.append(r.next_u32())
	check(expect.count(0) < expect.size(), "reference stream is all zeros")
	var r2 = Rng.new(0)
	r2.set_state(st)
	var got := PackedInt64Array()
	for i in 50:
		got.append(r2.next_u32())
	check_eq(got, expect, "stream after set_state")


func test_float_hex_round_trip() -> void:
	var g := _golden("floats.json")
	if g.is_empty():
		return
	var hexes: Array = g["hex"]
	check_eq(hexes.size(), 1000, "float count")
	var arr := State.b64_to_arr(String(g["b64"]))
	check_eq(arr.size(), hexes.size(), "base64 array length")
	var n_neg := 0
	var n_sub := 0
	var n_zero := 0
	for i in hexes.size():
		var h := String(hexes[i])
		var x := State.hex_to_f64(h)
		# Re-encoding must give the identical 8 bytes (catches -0.0 and subnormal flushing).
		if not check_eq(State.f64_to_hex(x), h, "hex round trip [%d]" % i):
			return
		if not check_eq(State.f64_to_hex(arr[i]), h, "base64 element [%d]" % i):
			return
		# Classify from the bits, not a decimal literal: Godot 4.7.2 parses
		# 2.2250738585072014e-308 as 0.0 (ARCHITECTURE §3 rule 5).
		var b := h.hex_decode()
		var biased_exp := ((b[7] & 0x7F) << 4) | (b[6] >> 4)
		if b[7] & 0x80:
			n_neg += 1
		if x == 0.0:
			n_zero += 1
		elif biased_exp == 0:
			n_sub += 1
	check(n_neg > 100 and n_sub > 100 and n_zero >= 2, "coverage: %d negative, %d subnormal, %d zero" % [n_neg, n_sub, n_zero])


func test_float_arithmetic_matches_python() -> void:
	var g := _golden("floats.json")
	if g.is_empty():
		return
	var hexes: Array = g["hex"]
	var n := hexes.size()
	for i in n:
		var x := State.hex_to_f64(String(hexes[i]))
		var y := State.hex_to_f64(String(hexes[(i + 1) % n]))
		var d := 0.0
		if y != 0.0:
			d = x / y
		if not (check_eq(State.f64_to_hex(x + y), String(g["add"][i]), "add [%d]" % i)
				and check_eq(State.f64_to_hex(x * y), String(g["mul"][i]), "mul [%d]" % i)
				and check_eq(State.f64_to_hex(d), String(g["div"][i]), "div [%d]" % i)
				and check_eq(State.f64_to_hex(sqrt(absf(x))), String(g["sqrt_abs"][i]), "sqrt [%d]" % i)):
			return
