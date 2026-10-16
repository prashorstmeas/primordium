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
