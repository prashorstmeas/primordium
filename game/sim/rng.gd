extends RefCounted
## xoshiro128** RNG (ARCHITECTURE §4.1, SIM_MODEL §7). Port of sim/src/primordium_sim/rng.py.
## All u32 arithmetic is masked; every intermediate stays below 2^36, so int64 never overflows.

const M := 0xFFFFFFFF

var s0 := 0
var s1 := 0
var s2 := 0
var s3 := 0
var _sqrt3 := sqrt(3.0)


func _init(s: int = 0) -> void:
	# Bare seed() resolves to the global @GlobalScope.seed(), not this method; self. is required.
	self.seed(s)


static func _rotl(x: int, k: int) -> int:
	return ((x << k) | (x >> (32 - k))) & M


@warning_ignore("shadowed_global_identifier")
func seed(s: int) -> void:
	var x := (s ^ 0x9E3779B9) & M
	if x == 0:
		x = 0x6D2B79F5
	var st: Array[int] = []
	for i in 4:
		x ^= (x << 13) & M
		x ^= x >> 17
		x ^= (x << 5) & M
		st.append(x)
	s0 = st[0]
	s1 = st[1]
	s2 = st[2]
	s3 = st[3]


func next_u32() -> int:
	var result := (_rotl((s1 * 5) & M, 7) * 9) & M
	var t := (s1 << 9) & M
	s2 ^= s0
	s3 ^= s1
	s1 ^= s2
	s0 ^= s3
	s2 ^= t
	s3 = _rotl(s3, 11)
	return result


func uniform() -> float:
	return float(next_u32()) / 4294967296.0


func randint(n: int) -> int:
	return int(floor(uniform() * n))


func irwin_hall() -> float:
	var u1 := uniform()
	var u2 := uniform()
	var u3 := uniform()
	var u4 := uniform()
	return ((((u1 + u2) + u3) + u4) - 2.0) * _sqrt3


func get_state() -> PackedInt64Array:
	return PackedInt64Array([s0, s1, s2, s3])


func set_state(st: PackedInt64Array) -> void:
	s0 = st[0] & M
	s1 = st[1] & M
	s2 = st[2] & M
	s3 = st[3] & M
