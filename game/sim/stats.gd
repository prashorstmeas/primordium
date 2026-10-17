extends RefCounted
## Check-interval stats and ending evaluation (SIM_MODEL §13). Port of stats.py.
## Sums are explicit left-to-right loops (ARCHITECTURE §3 rule 8).

const World := preload("res://sim/world.gd")
const Cells := preload("res://sim/cells.gd")

const RUNNING := 0
const WIN := 1
const EXTINCTION := 2
const ERROR_CATASTROPHE := 3
const TIMEOUT := 4
const OUTCOME_NAMES: PackedStringArray = ["RUNNING", "WIN", "EXTINCTION", "ERROR_CATASTROPHE", "TIMEOUT"]

const COLUMNS: PackedStringArray = ["tick", "stage", "vent", "pop", "median_gen", "mean_p", "mean_q",
		"mean_h", "mean_r", "mean_s", "mean_m", "mean_L", "mean_func_frac", "median_p", "median_q",
		"median_L", "births", "deaths", "named_clades", "criteria_met", "streak_gens"]


static func mean_f(xs: PackedFloat64Array) -> float:
	var total := 0.0
	for x in xs:
		total += x
	return total / xs.size()


static func mean_i(xs: PackedInt64Array) -> float:
	var total := 0.0
	for x in xs:
		total += x
	return total / xs.size()


static func median_f(xs: PackedFloat64Array) -> float:
	var s := xs.duplicate()
	s.sort()
	var n := s.size()
	@warning_ignore("integer_division")
	var mid := n / 2
	if n % 2 == 1:
		return s[mid]
	return (s[mid - 1] + s[mid]) / 2.0


static func median_i(xs: PackedInt64Array) -> float:
	var s := xs.duplicate()
	s.sort()
	var n := s.size()
	@warning_ignore("integer_division")
	var mid := n / 2
	if n % 2 == 1:
		return float(s[mid])
	return (s[mid - 1] + s[mid]) / 2.0


## Stats for the current tick (after the increment). Empty population gives zeros.
static func compute_row(sim: RefCounted) -> Dictionary:
	var c: RefCounted = sim.cells
	var K: Dictionary = sim.params.values
	var t: int = sim.tick
	var n: int = c.size()
	var row := {"tick": t, "stage": World.stage(K, t), "vent": World.vent_strength(K, t), "pop": n}
	if n == 0:
		for k in COLUMNS.slice(4, 16):
			row[k] = 0.0
	else:
		var fn := PackedFloat64Array()
		fn.resize(n)
		for k in n:
			fn[k] = float(Cells.popcount(c.loci[k])) / float(c.L[k])
		row["median_gen"] = median_i(c.gen)
		row["mean_p"] = mean_f(c.p)
		row["mean_q"] = mean_f(c.q)
		row["mean_h"] = mean_f(c.h)
		row["mean_r"] = mean_f(c.r)
		row["mean_s"] = mean_f(c.s)
		row["mean_m"] = mean_f(c.m)
		row["mean_L"] = mean_i(c.L)
		row["mean_func_frac"] = mean_f(fn)
		row["median_p"] = median_f(c.p)
		row["median_q"] = median_f(c.q)
		row["median_L"] = median_i(c.L)
	row["births"] = sim.births_since_check
	row["deaths"] = sim.deaths_since_check
	row["named_clades"] = sim.phylo.names.size()
	return row


static func luca_criteria(K: Dictionary, row: Dictionary) -> bool:
	return (row["vent"] == 0.0 and row["pop"] >= K["min_pop"] and row["median_p"] <= K["max_p"]
			and row["median_q"] >= K["min_q"] and row["median_L"] >= K["min_L"]
			and row["mean_func_frac"] >= K["min_func_frac"])


## Run a check at sim.tick: record a stats row and update the outcome (§13).
static func check(sim: RefCounted) -> Dictionary:
	var K: Dictionary = sim.params.values
	var row := compute_row(sim)
	var met := false
	if row["pop"] == 0:
		sim.outcome = EXTINCTION
	else:
		if row["mean_func_frac"] < K["err_cat_frac"]:
			sim.err_cat_count += 1
		else:
			sim.err_cat_count = 0
		if sim.err_cat_count >= int(K["err_cat_checks"]):
			sim.outcome = ERROR_CATASTROPHE
		else:
			met = luca_criteria(K, row)
			if not met:
				sim.streak_start = -1
			else:
				if sim.streak_start < 0:
					sim.streak_start = int(row["median_gen"])  # floor: median_gen >= 0
				if row["median_gen"] - sim.streak_start >= int(K["luca_generations"]):
					sim.outcome = WIN
					sim.luca_node = sim.phylo.mrca(sim.cells.node)
	if sim.outcome == RUNNING and sim.tick >= int(K["max_ticks"]):
		sim.outcome = TIMEOUT
	row["criteria_met"] = int(met)
	row["streak_gens"] = row["median_gen"] - sim.streak_start if sim.streak_start >= 0 else 0.0
	sim.births_since_check = 0
	sim.deaths_since_check = 0
	sim.stats_history.append(row)
	return row
