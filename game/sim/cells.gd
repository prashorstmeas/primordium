extends RefCounted
## Struct-of-arrays cell storage and compaction (SIM_MODEL §5). Port of cells.py.
## Column order is also the canonical per-cell byte order (ARCHITECTURE §4.3).

const INT_COLS: PackedStringArray = ["cell_id", "node", "x", "y", "L", "loci", "gen", "shelter_until"]
const FLOAT_COLS: PackedStringArray = ["energy", "mass", "p", "q", "h", "r", "s", "m"]

var cell_id := PackedInt64Array()
var node := PackedInt64Array()
var x := PackedInt64Array()
var y := PackedInt64Array()
var L := PackedInt64Array()
var loci := PackedInt64Array()
var gen := PackedInt64Array()
var shelter_until := PackedInt64Array()
var energy := PackedFloat64Array()
var mass := PackedFloat64Array()
var p := PackedFloat64Array()
var q := PackedFloat64Array()
var h := PackedFloat64Array()
var r := PackedFloat64Array()
var s := PackedFloat64Array()
var m := PackedFloat64Array()


func size() -> int:
	return cell_id.size()


## Append one cell: `ints` in INT_COLS order, `floats` in FLOAT_COLS order.
func append(ints: PackedInt64Array, floats: PackedFloat64Array) -> void:
	cell_id.append(ints[0])
	node.append(ints[1])
	x.append(ints[2])
	y.append(ints[3])
	L.append(ints[4])
	loci.append(ints[5])
	gen.append(ints[6])
	shelter_until.append(ints[7])
	energy.append(floats[0])
	mass.append(floats[1])
	p.append(floats[2])
	q.append(floats[3])
	h.append(floats[4])
	r.append(floats[5])
	s.append(floats[6])
	m.append(floats[7])


## Remove flagged cells, keeping the order of the rest.
func compact(dead: PackedByteArray) -> void:
	var n := size()
	var j := 0
	for k in n:
		if dead[k]:
			continue
		if j != k:
			cell_id[j] = cell_id[k]
			node[j] = node[k]
			x[j] = x[k]
			y[j] = y[k]
			L[j] = L[k]
			loci[j] = loci[k]
			gen[j] = gen[k]
			shelter_until[j] = shelter_until[k]
			energy[j] = energy[k]
			mass[j] = mass[k]
			p[j] = p[k]
			q[j] = q[k]
			h[j] = h[k]
			r[j] = r[k]
			s[j] = s[k]
			m[j] = m[k]
		j += 1
	cell_id.resize(j)
	node.resize(j)
	x.resize(j)
	y.resize(j)
	L.resize(j)
	loci.resize(j)
	gen.resize(j)
	shelter_until.resize(j)
	energy.resize(j)
	mass.resize(j)
	p.resize(j)
	q.resize(j)
	h.resize(j)
	r.resize(j)
	s.resize(j)
	m.resize(j)


static func popcount(v: int) -> int:
	var c := 0
	while v != 0:
		v &= v - 1
		c += 1
	return c
