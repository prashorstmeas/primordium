extends RefCounted
## Energy, growth, death and movement scoring (SIM_MODEL §8, §9, §11). Port of metabolism.py.
## Expressions keep the spec's left-to-right order; min() is written out with Python's tie rule.
## `K` is a Consts object (sim.gd) so the hot loop reads typed members, not a Dictionary.


## Movement score of one site for one cell (§11). Consumes nothing.
static func site_score(K: Object, p: float, q: float, h: float, alk: float, h2: float, co2: float,
		org: float, heat: float) -> float:
	var g_nat := (4.0 * alk) * (1.0 - alk)
	var sub := co2 if co2 < h2 else h2
	var dh := h - heat
	return ((((K.k_nat * p) * g_nat
			+ (((K.k_pump * q) * (1.0 - p)) * sub) / (K.km_sub + sub))
			+ ((K.k_org * p) * org) / (K.km_org + org)) - (K.c_heat * dh) * dh)


## income - cost for one cell at site c (§8). Consumes H2, CO2 and ORG at c.
static func energy_delta(K: Object, c: int, p: float, q: float, h: float, m: float, L: int,
		n_func: int, mass: float, sheltered: bool, H2: PackedFloat64Array, CO2: PackedFloat64Array,
		ALK: PackedFloat64Array, HEAT: PackedFloat64Array, ORG: PackedFloat64Array) -> float:
	var alk := ALK[c]
	var g_nat := (4.0 * alk) * (1.0 - alk)
	var e_nat: float = (K.k_nat * p) * g_nat

	var h2 := H2[c]
	var co2 := CO2[c]
	var sub := co2 if co2 < h2 else h2
	var e_pmax: float = (((K.k_pump * q) * (1.0 - p)) * sub) / (K.km_sub + sub)
	var need: float = K.c_sub * e_pmax
	var take := need
	if h2 < take:
		take = h2
	if co2 < take:
		take = co2
	var e_pump := (e_pmax * take) / need if need > 0.0 else 0.0
	H2[c] = h2 - take
	CO2[c] = co2 - take

	var org := ORG[c]
	var up: float = ((K.k_org * p) * org) / (K.km_org + org)
	var take_o := org if org < up else up
	ORG[c] = org - take_o
	var e_org := take_o

	var income: float = ((e_nat + e_pump) + e_org) * (1.0 + K.beta_locus * n_func)

	var dh := h - HEAT[c]
	var cost: float = ((((mass * (K.c_base + K.c_leak * p) + K.c_pump * q) + (K.c_heat * dh) * dh)
			+ K.c_locus * L) + K.c_move * m)
	if sheltered:
		cost = cost * K.shelter_cost_mult
	return income - cost
