extends RefCounted
## Sim: new(params, seed), step(), queue_event(), outcome (ARCHITECTURE §2, SIM_MODEL §6).
## GDScript port of sim/src/primordium_sim/sim.py. No class_name; load via preload.

const World := preload("res://sim/world.gd")
const Cells := preload("res://sim/cells.gd")
const Rng := preload("res://sim/rng.gd")
const Phylogeny := preload("res://sim/phylogeny.gd")
const Events := preload("res://sim/events.gd")
const Stats := preload("res://sim/stats.gd")
const State := preload("res://sim/state.gd")
const Metabolism := preload("res://sim/metabolism.gd")
const Mutation := preload("res://sim/mutation.gd")

const H2 := World.H2
const CO2 := World.CO2
const ALK := World.ALK
const HEAT := World.HEAT
const ORG := World.ORG


## Typed copies of the params the per-cell code reads (faster than Dictionary lookups).
class Consts:
	var k_nat: float
	var k_pump: float
	var km_sub: float
	var k_org: float
	var km_org: float
	var c_sub: float
	var c_heat: float
	var beta_locus: float
	var c_base: float
	var c_leak: float
	var c_pump: float
	var c_locus: float
	var c_move: float
	var shelter_cost_mult: float
	var shelter_mortality_mult: float
	var mu_max: float
	var mu_min: float
	var back_mut_frac: float
	var len_mut_scale: float
	var trait_mut_scale: float
	var sigma_trait: float
	var L_max: int
	var L_min: int
	var move_prob: float
	var e_reserve: float
	var growth_eff: float
	var m_min: float
	var d0: float
	var d_crowd: float
	var k_per_site: int
	var div_cost_base: float
	var div_cost_fidelity: float
	var n_max: int
	var s_min: float
	var s_max: float
	var functional_min_frac: float
	var check_interval: int
	var prune_interval: int
	var max_ticks: int
	var grid_w: int
	var grid_h: int

	func _init(values: Dictionary) -> void:
		for prop in get_property_list():
			var name: String = prop.name
			if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				assert(values.has(name), "params missing " + name)
				set(name, values[name])


var params: RefCounted
var run_seed: int
var K: Consts
var world: World
var rng: Rng
var cells: Cells
var phylo: Phylogeny
var tick := 0
var next_cell_id := 0
var outcome := Stats.RUNNING
var luca_node := -1
var streak_start := -1
var err_cat_count := 0
var cooldown_ready := {"SHELTER": 0, "RELOCATE": 0, "STRESS": 0}
var births_since_check := 0
var deaths_since_check := 0
var stats_history: Array[Dictionary] = []
var event_log: Array[Dictionary] = []  # every applied or rejected event, with its result
var _scheduled: Dictionary = {}  # tick -> Array of events, in schedule order


func _init(p: RefCounted, seed_value: int) -> void:
	params = p
	run_seed = seed_value
	K = Consts.new(p.values)
	world = World.new(p.values, p.minerals, p.fields)
	rng = Rng.new(seed_value)
	cells = Cells.new()
	phylo = Phylogeny.new()
	_seed_population()


# --- setup -----------------------------------------------------------------------------

func s_abs(s: float) -> float:
	return K.s_min + (K.s_max - K.s_min) * s


## §5.1: one randint per cell for the site, then Irwin-Hall jitter for p q h r s m.
func _seed_population() -> void:
	var v: Dictionary = params.values
	var alk := world.F[ALK]
	var gmin: float = v["seed_gnat_min"]
	var candidates := PackedInt64Array()
	for i in world.n:
		if (4.0 * alk[i]) * (1.0 - alk[i]) >= gmin:
			candidates.append(i)
	assert(not candidates.is_empty(), "no site has G_nat >= seed_gnat_min; check params and warm-up")
	var init := PackedFloat64Array([v["init_p"], v["init_q"], v["init_h"], v["init_r"], v["init_s"],
			v["init_m"]])
	var sigma: float = v["sigma_init"]
	var L_init: int = v["L_init"]
	var full := (1 << L_init) - 1
	var gw := K.grid_w
	for _i in int(v["n_init"]):
		var site := candidates[rng.randint(candidates.size())]
		var tr := PackedFloat64Array()
		for j in 6:
			tr.append(Mutation.clamp01(init[j] + sigma * rng.irwin_hall()))
		var nd := phylo.new_node(Phylogeny.ROOT, 0, 0, tr, L_init, L_init)
		@warning_ignore("integer_division")
		var sy := site / gw
		cells.append(PackedInt64Array([next_cell_id, nd, site % gw, sy, L_init, full, 0, -1]),
				PackedFloat64Array([float(v["e_reserve"]) * 0.5, s_abs(tr[4]) * 0.5,
					tr[0], tr[1], tr[2], tr[3], tr[4], tr[5]]))
		next_cell_id += 1


# --- events ----------------------------------------------------------------------------

## Schedule evt for the next tick to execute (evt.t = sim.tick).
func queue_event(evt: Dictionary) -> void:
	var e := evt.duplicate(true)
	e["t"] = tick
	schedule_event(e)


## Schedule evt at its own "t" (used when replaying a saved log).
func schedule_event(evt: Dictionary) -> void:
	var t := int(evt["t"])
	if not _scheduled.has(t):
		_scheduled[t] = []
	_scheduled[t].append(evt)


func cell_positions() -> Dictionary:
	var pos := {}
	for k in cells.size():
		pos[cells.cell_id[k]] = k
	return pos


func _apply_events() -> void:
	if not _scheduled.has(tick):
		return
	var evts: Array = _scheduled[tick]
	_scheduled.erase(tick)
	for evt: Dictionary in evts:
		var res: Array = Events.apply_event(self, evt)
		var logged := evt.duplicate(true)
		logged["accepted"] = res[0]
		logged["reason"] = res[1]
		event_log.append(logged)


# --- tick ------------------------------------------------------------------------------

## Advance exactly one tick (§6). Does nothing once the run has ended.
func step() -> void:
	if outcome != Stats.RUNNING:
		return
	var t := tick

	_apply_events()                                             # 1
	world.step_fields(t)                                        # 2-5

	var c := cells
	var n := c.size()
	var w := K.grid_w
	var h := K.grid_h
	var occ := PackedInt64Array()                               # 6
	occ.resize(world.n)
	for k in n:
		occ[c.y[k] * w + c.x[k]] += 1

	var perm := PackedInt64Array()                              # 7
	perm.resize(n)
	for i in n:
		perm[i] = i
	for i in range(n - 1, 0, -1):
		var j := rng.randint(i + 1)
		var tmp := perm[i]
		perm[i] = perm[j]
		perm[j] = tmp

	var fH2 := world.F[H2]
	var fCO2 := world.F[CO2]
	var fALK := world.F[ALK]
	var fHEAT := world.F[HEAT]
	var fORG := world.F[ORG]
	var cx := c.x
	var cy := c.y
	var cL := c.L
	var cloci := c.loci
	var cgen := c.gen
	var cshel := c.shelter_until
	var cnode := c.node
	var cE := c.energy
	var cM := c.mass
	var cp := c.p
	var cq := c.q
	var ch := c.h
	var cr := c.r
	var cs := c.s
	var cm := c.m
	var dead := PackedByteArray()
	dead.resize(n)
	var n_dead := 0
	var b_ints: Array[PackedInt64Array] = []
	var b_floats: Array[PackedFloat64Array] = []

	for k in perm:                                              # 8
		var u_move := rng.uniform()
		var u_death := rng.uniform()
		var p := cp[k]
		var q := cq[k]
		var hh := ch[k]
		var m := cm[k]
		var x := cx[k]
		var y := cy[k]
		var site := y * w + x

		# move: score the current site, then N, E, S, W
		if u_move < K.move_prob * m:
			var best := Metabolism.site_score(K, p, q, hh, fALK[site], fH2[site], fCO2[site],
					fORG[site], fHEAT[site])
			var bx := x
			var by := y
			for d in 4:
				var nx := x + (1 if d == 1 else (-1 if d == 3 else 0))
				var ny := y + (-1 if d == 0 else (1 if d == 2 else 0))
				if 0 <= nx and nx < w and 0 <= ny and ny < h:
					var ns := ny * w + nx
					var sc := Metabolism.site_score(K, p, q, hh, fALK[ns], fH2[ns], fCO2[ns],
							fORG[ns], fHEAT[ns])
					if sc > best:
						best = sc
						bx = nx
						by = ny
			if bx != x or by != y:
				occ[site] -= 1
				x = bx
				y = by
				site = y * w + x
				occ[site] += 1
				cx[k] = x
				cy[k] = y

		# metabolise
		var sheltered := t < cshel[k]
		var L := cL[k]
		var loci := cloci[k]
		var mass := cM[k]
		var energy := cE[k] + Metabolism.energy_delta(K, site, p, q, hh, m, L, Cells.popcount(loci),
				mass, sheltered, fH2, fCO2, fALK, fHEAT, fORG)

		# grow
		if energy > K.e_reserve:
			mass = mass + (energy - K.e_reserve) * K.growth_eff
			energy = K.e_reserve
		if energy < 0.0:
			mass = mass + energy
			energy = 0.0
		cE[k] = energy
		cM[k] = mass

		# die?
		var is_dead := mass < K.m_min
		if not is_dead:
			var crowd := occ[site] - K.k_per_site
			var d := K.d0 + K.d_crowd * (crowd if crowd > 0 else 0)
			if sheltered:
				d = d * K.shelter_mortality_mult
			is_dead = u_death < d
		if is_dead:
			dead[k] = 1
			n_dead += 1
			occ[site] -= 1
			continue

		# divide?
		var r := cr[k]
		var div_cost := K.div_cost_base + K.div_cost_fidelity * r
		if not (mass >= s_abs(cs[k]) and energy >= div_cost
				and (n - n_dead) + b_ints.size() < K.n_max):
			continue
		energy = (energy - div_cost) * 0.5
		mass = mass * 0.5
		cE[k] = energy
		cM[k] = mass
		var g := cgen[k] + 1
		cgen[k] = g
		var old := cnode[k]
		var parent_traits := PackedFloat64Array([p, q, hh, r, cs[k], m])
		var n_func := Cells.popcount(loci)
		cnode[k] = phylo.new_node(old, t, g, parent_traits, L, n_func)
		var child_id := next_cell_id
		next_cell_id += 1
		var child_traits := parent_traits.duplicate()
		var res := Mutation.mutate_child(K, rng, Mutation.mutation_rate(K, r), L, loci, child_traits)
		var L2 := res[0]
		var loci2 := res[1]
		var n_func2 := Cells.popcount(loci2)
		var child_node := phylo.new_node(old, t, g, child_traits, L2, n_func2)
		if float(n_func2) / float(L2) < K.functional_min_frac:
			continue  # non-viable: discarded; its node is pruned later
		b_ints.append(PackedInt64Array([child_id, child_node, x, y, L2, loci2, g, -1]))
		b_floats.append(PackedFloat64Array([energy, mass, child_traits[0], child_traits[1],
				child_traits[2], child_traits[3], child_traits[4], child_traits[5]]))
		occ[site] += 1

	c.compact(dead)                                             # 9
	for i in b_ints.size():
		c.append(b_ints[i], b_floats[i])
	births_since_check += b_ints.size()
	deaths_since_check += n_dead

	tick = t + 1                                                # 10
	if tick % K.check_interval == 0 or c.size() == 0 or tick >= K.max_ticks:
		Stats.check(self)
	if tick % K.prune_interval == 0:                            # 11
		phylo.prune(c.node)


func run(ticks: int = -1) -> void:
	var end := K.max_ticks if ticks < 0 else tick + ticks
	while outcome == Stats.RUNNING and tick < end:
		step()


# --- outputs ---------------------------------------------------------------------------

func outcome_name() -> String:
	return Stats.OUTCOME_NAMES[outcome]


func state_bytes() -> PackedByteArray:
	return State.state_bytes(self)


func state_hash() -> String:
	return State.state_hash(self)


func dump_state() -> Dictionary:
	return State.dump_state(self)


func export_newick() -> String:
	phylo.prune(cells.node)
	var node_cell := {}
	for k in cells.size():
		node_cell[cells.node[k]] = cells.cell_id[k]
	return phylo.newick(node_cell)
