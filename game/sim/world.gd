extends RefCounted
## Fields, boundaries, diffusion, reactions, vent schedule (SIM_MODEL §2-4). Port of world.py.
## Python updates whole arrays with NumPy; every expression there is element-wise, so these
## scalar loops give each site the identical result.

const H2 := 0
const CO2 := 1
const ALK := 2
const HEAT := 3
const ORG := 4
const D_KEYS: PackedStringArray = ["D_h2", "D_co2", "D_alk", "D_heat", "D_org"]

var v: Dictionary
var w: int
var h: int
var n: int
var D := PackedFloat64Array()
var F: Array[PackedFloat64Array] = []  # F[k][y * w + x]
var mineral := PackedByteArray()  # 1 where the site has minerals
var top := PackedInt64Array()
var vent := PackedInt64Array()
var seep := PackedInt64Array()
var fixed: Array[PackedByteArray] = []  # fixed[k][i] = 1: field k is Dirichlet at site i
var react_h2 := PackedByteArray()
var react_co2 := PackedByteArray()
var react_org := PackedByteArray()
var zones: Array[PackedInt64Array] = []  # [x, y, until] in creation order
var _scratch := PackedFloat64Array()


func _init(values: Dictionary, minerals: PackedByteArray, fields: Array[PackedFloat64Array]) -> void:
	v = values
	w = values["grid_w"]
	h = values["grid_h"]
	n = w * h
	for k in D_KEYS:
		D.append(float(values[k]))
	for f in fields:
		F.append(f.duplicate())
	mineral.resize(n)
	for i in n:
		mineral[i] = 1 if minerals[i] != 0 else 0
	var vx0: int = values["vent_x0"]
	var vx1: int = values["vent_x1"]
	for xx in w:
		top.append(xx)
		var b := (h - 1) * w + xx
		if xx >= vx0 and xx < vx1:
			vent.append(b)
		else:
			seep.append(b)
	for k in 5:
		var fk := PackedByteArray()
		fk.resize(n)
		for xx in w:
			fk[xx] = 1
		fixed.append(fk)
	for xx in w:
		fixed[H2][(h - 1) * w + xx] = 1
	for i in vent:
		fixed[ALK][i] = 1
		fixed[HEAT][i] = 1
	react_h2.resize(n)
	react_co2.resize(n)
	react_org.resize(n)
	for i in n:
		react_h2[i] = 1 if mineral[i] and not fixed[H2][i] else 0
		react_co2[i] = 1 if mineral[i] and not fixed[CO2][i] else 0
		react_org[i] = 1 if mineral[i] and not fixed[ORG][i] else 0
	_scratch.resize(n)


static func vent_strength(values: Dictionary, t: int) -> float:
	var s1: int = values["stage1_end"]
	var s2: int = values["stage2_end"]
	if t < s1:
		return 1.0
	if t < s2:
		@warning_ignore("integer_division")
		var k: int = (t - s1) / (int(values["flicker_period"]) / 2)  # both >= 0: same as Python //
		return 1.0 if k % 2 == 0 else 1.0 - float(values["flicker_amp"])
	var x: float = 1.0 - float(t - s2) / float(values["wane_ticks"])
	return x if x > 0.0 else 0.0


static func stage(values: Dictionary, t: int) -> int:
	if t < int(values["stage1_end"]):
		return 1
	if t < int(values["stage2_end"]):
		return 2
	return 3


func apply_boundaries(vs: float) -> void:
	var co2_ocean: float = v["co2_ocean"]
	var h2_seep: float = v["h2_seep"]
	var h2_vent: float = v["h2_vent"]
	for i in top:
		F[H2][i] = 0.0
		F[CO2][i] = co2_ocean
		F[ALK][i] = 0.0
		F[HEAT][i] = 0.0
		F[ORG][i] = 0.0
	var h2v := h2_seep + (h2_vent - h2_seep) * vs
	var alkv: float = float(v["alk_vent"]) * vs
	var heatv: float = float(v["heat_vent"]) * vs
	for i in vent:
		F[H2][i] = h2v
		F[ALK][i] = alkv
		F[HEAT][i] = heatv
	for i in seep:
		F[H2][i] = h2_seep


## One explicit 5-point step with no-flux edges (§3.1), in place via a scratch buffer.
func diffuse(k: int) -> void:
	var G := F[k]
	var out := _scratch
	var d := D[k]
	for yy in h:
		var row := yy * w
		for xx in w:
			var i := row + xx
			var g := G[i]
			var nn := G[i - w] if yy > 0 else g
			var ss := G[i + w] if yy < h - 1 else g
			var ww := G[i - 1] if xx > 0 else g
			var ee := G[i + 1] if xx < w - 1 else g
			out[i] = g + d * ((((nn + ss) + ww) + ee) - 4.0 * g)
	_scratch = G
	F[k] = out


func diffuse_all() -> void:
	for k in 5:
		diffuse(k)


## Site indices within stress_radius of (x, y), ascending.
func zone_sites(x: int, y: int) -> PackedInt64Array:
	var r: int = v["stress_radius"]
	var out := PackedInt64Array()
	for yy in range(maxi(0, y - r), mini(h, y + r + 1)):
		for xx in range(maxi(0, x - r), mini(w, x + r + 1)):
			if (xx - x) * (xx - x) + (yy - y) * (yy - y) <= r * r:
				out.append(yy * w + xx)
	return out


## §3.3 at every site where the field is not Dirichlet.
func reactions(t: int) -> void:
	var k_abio: float = v["k_abio"]
	var alk_decay: float = v["alk_decay"]
	var heat_loss: float = v["heat_loss"]
	var org_decay: float = v["org_decay"]
	var fH2 := F[H2]
	var fCO2 := F[CO2]
	var fALK := F[ALK]
	var fHEAT := F[HEAT]
	var fORG := F[ORG]
	var fixA := fixed[ALK]
	var fixH := fixed[HEAT]
	var fixO := fixed[ORG]
	for i in n:
		var h2 := fH2[i]
		var co2 := fCO2[i]
		var sub := co2 if co2 < h2 else h2  # min(H2, CO2) with Python's tie rule
		var a := k_abio * sub
		if react_h2[i]:
			fH2[i] = h2 - a
		if react_co2[i]:
			fCO2[i] = co2 - a
		if react_org[i]:
			fORG[i] = fORG[i] + a
		if not fixA[i]:
			fALK[i] = fALK[i] - alk_decay * fALK[i]
		if not fixH[i]:
			fHEAT[i] = fHEAT[i] - heat_loss * fHEAT[i]
		if not fixO[i]:
			fORG[i] = fORG[i] - org_decay * fORG[i]
	var kept: Array[PackedInt64Array] = []
	for z in zones:
		if z[2] > t:
			kept.append(z)
	zones = kept
	var cap: float = v["heat_cap"]
	var rate: float = v["stress_heat_rate"]
	for z in zones:
		for i in zone_sites(z[0], z[1]):
			if fixH[i]:
				continue
			var hv := fHEAT[i] + rate
			fHEAT[i] = hv if hv < cap else cap  # min(heat_cap, HEAT + rate)


## Tick steps 2-5 (§6). Returns the vent strength used.
func step_fields(t: int) -> float:
	var vs := vent_strength(v, t)
	apply_boundaries(vs)
	diffuse_all()
	apply_boundaries(vs)
	reactions(t)
	return vs
