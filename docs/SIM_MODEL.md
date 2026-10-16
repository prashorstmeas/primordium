# Simulation Model — Vent to LUCA (MVP)

Normative spec for the simulation core. The Python package (`sim/`) is the **reference implementation**. The Godot port (`game/sim/`) must reproduce it bit-for-bit (see `ARCHITECTURE.md` §4–5).
Change this document, the Python reference and the golden files **together**.

> **Honesty note.** This is a qualitative, dimensionless model built to make real mechanisms *playable*: chemiosmosis, the leaky-membrane hypothesis, mutation–selection balance and the error threshold. It is not a quantitative bioenergetics model. The in-game text must not claim numerical realism.

---

## 1. Units and conventions

- All quantities are dimensionless. One **tick** is the time step.
- Grid: `grid_w × grid_h` sites (default 64 × 64). Site index `i = y * grid_w + x`. Row `y = 0` is the **ocean** (top); row `y = grid_h − 1` is the **vent floor** (bottom).
- All floating-point state is IEEE-754 binary64. No float32 anywhere in the core.
- "Draw" means one call to the simulation RNG (§7). Draw order is part of this spec.

## 2. World layout (fixed per params, independent of run seed)

- **Vent sites:** bottom-row sites with `vent_x0 ≤ x < vent_x1`.
- **Mineral sites** (Fe/Ni-sulfide catalytic surfaces): created with a *world* RNG seeded by `world_seed`. Iterate sites in index order; site is mineral if `uniform() < mineral_density`.
- **Initial fields:** produced at build time by running fields-only steps (§3–4 with stage-1 vent strength, no cells) for `warmup_ticks`, starting from all fields = 0 except the boundaries. The result is shipped in `params.compiled.json` (`ARCHITECTURE.md` §5). The game never recomputes warm-up.

## 3. Fields

Five scalar fields per site, each with a diffusion coefficient. Stability requires every `D ≤ 0.24`, asserted at load.

| Field | Meaning | D param | Sink / source in the interior |
|---|---|---|---|
| `H2` | electron donor | `D_h2` | consumed by cells and abiotic synthesis |
| `CO2` | carbon / electron acceptor | `D_co2` | consumed by cells and abiotic synthesis |
| `ALK` | alkalinity, 0–1 (pH = 6 + 4·ALK) | `D_alk` | neutralisation decay `alk_decay` |
| `HEAT` | temperature, 0–1 (can exceed 1 under stress, capped at `heat_cap`) | `D_heat` | heat loss `heat_loss` |
| `ORG` | dissolved organics (food) | `D_org` | decay `org_decay`; produced abiotically; consumed by cells |

### 3.1 Diffusion (explicit 5-point stencil, double-buffered)

For each field `F`, for every site in index order:

```
n = F[up] ; s = F[down] ; w = F[left] ; e = F[right]     # missing neighbour → use F[c] (no-flux)
F_new[c] = F[c] + D * ((((n + s) + w) + e) - 4.0 * F[c])
```

The parenthesisation is normative. NumPy may be used in Python if the array expression has exactly this form and evaluation order.

### 3.2 Boundaries (Dirichlet, applied before and after the interior update — see §6)

- **Top row (ocean):** `H2 = 0`, `CO2 = co2_ocean`, `ALK = 0`, `HEAT = 0`, `ORG = 0`.
- **Vent sites:** `H2 = h2_seep + (h2_vent − h2_seep) · v`, `ALK = alk_vent · v`, `HEAT = heat_vent · v`, with `v = vent_strength(t)` (§4). `CO2` and `ORG` are no-flux.
- **Other bottom-row sites:** `H2 = h2_seep` (serpentinisation seep). All other fields are no-flux.
- **Side columns:** no-flux for all fields.

### 3.3 Interior reactions (after diffusion, in this order)

1. **Abiotic synthesis** at mineral sites: `a = k_abio * min(H2, CO2)`, then `H2 -= a`, `CO2 -= a`, `ORG += a`.
2. **Decays:** `ALK -= alk_decay * ALK`, `HEAT -= heat_loss * HEAT`, `ORG -= org_decay * ORG`.
3. **Heat-stress zones** (player events): first drop zones with `until ≤ t`. Then for each remaining zone in creation order, for each site with `dx² + dy² ≤ stress_radius²`: `HEAT = min(heat_cap, HEAT + stress_heat_rate)`.

Reactions never change a field at a site where that field is Dirichlet (§3.2). For example, ALK and HEAT at vent sites don't decay or take stress heat, and H2 on the bottom row isn't consumed by abiotic synthesis (`a` is still computed and still feeds CO2 and ORG there). Cells *can* consume H2, CO2 and ORG at Dirichlet sites during step 8; the boundary values are restored at step 2 of the next tick.

`min(a, b)` everywhere in this spec means `b if b < a else a` (Python's rule for ties, which matters for ±0). `min` of three values applies the rule left to right.

## 4. Environment schedule

`vent_strength(t)`:

```
if t < stage1_end:                 v = 1
elif t < stage2_end:               k = (t - stage1_end) // (flicker_period // 2)
                                   v = 1 if k % 2 == 0 else 1 - flicker_amp
else:                              v = max(0, 1 - (t - stage2_end) / wane_ticks)
```

`stage` = 1, 2 or 3 accordingly. "Vent off" means `v == 0`, which first holds at `t = stage2_end + wane_ticks`.

## 5. Cell state

| Field | Type | Notes |
|---|---|---|
| `cell_id` | int | unique, monotonically increasing from 0, never reused |
| `node` | int | current phylogeny node id (§12) |
| `x, y` | int | site coordinates |
| `energy` | f64 | ≥ 0 |
| `mass` | f64 | |
| `p` | f64 [0,1] | **membrane permeability**: leaky harvests natural gradient and organics, but leaks, and short-circuits pumps |
| `q` | f64 [0,1] | **pump investment**: chemiosmotic coupling powered by H₂ + CO₂ |
| `h` | f64 [0,1] | heat optimum |
| `r` | f64 [0,1] | **replication fidelity** investment: lowers mutation rate, raises division cost |
| `s` | f64 [0,1] | division size, mapped to `s_abs = s_min + (s_max − s_min) · s` |
| `m` | f64 [0,1] | motility |
| `L` | int | genome length, `L_min ≤ L ≤ L_max` (`L_max ≤ 62`) |
| `loci` | int bitmask | bit `i` (`i < L`) = 1 if locus `i` is functional |
| `gen` | int | generation number (parent's + 1) |
| `shelter_until` | int | tick until which shelter applies; −1 if none |

Derived: `n_func = popcount(loci)`, `func_frac = n_func / L`, `mu = mu_max − r · (mu_max − mu_min)`.

A cell's `gen` always equals the `gen` of its current phylogeny node. Division is fission into two daughters, so the **parent's** `gen` also increases by 1 (§10).

### 5.1 Initial population (after loading warmed-up fields)

Candidate sites are those with `G_nat ≥ seed_gnat_min` (§8), in index order. For `k` in `0 … n_init−1`: site = `candidates[randint(len(candidates))]`. Cell traits are `init_<trait> + sigma_init · irwin_hall()` clamped to [0,1], in trait order `p, q, h, r, s, m`. `L = L_init` with all loci functional, `energy = e_reserve · 0.5`, `mass = s_abs(s) · 0.5`, `gen = 0`. Each initial cell gets a phylogeny root child of a single synthetic root node `0`. The root has `gen = −1` (so first branches have length 1) and `birth_tick = 0`; initial cells' nodes get ids `1 … n_init` in cell order, `gen = 0`, `birth_tick = 0`.

## 6. Tick order (normative)

At tick `t`:

1. **Apply player events** scheduled for tick `t`, in log order (§14). Rejected events are logged as rejected.
2. Compute `v = vent_strength(t)`; apply boundaries (§3.2).
3. Diffuse all fields in the order `H2, CO2, ALK, HEAT, ORG` (§3.1).
4. Apply boundaries again.
5. Interior reactions (§3.3).
6. Build `occ[site]` = number of living cells per site.
7. Draw a permutation of living-cell indices (Fisher–Yates, §7).
8. For each cell in permutation order: draw `u_move` then `u_death`, then **move → metabolise → grow → die? → divide?** (§8–11). Births go to a pending list; deaths are flagged. `occ` is kept current throughout: a move updates both sites, a death decrements its site, and a viable birth increments its site immediately.
9. Remove dead cells (stable compaction preserving order), then append births in pending order. (The living list is therefore always in ascending `cell_id`.)
10. `t += 1`. If `t % check_interval == 0`, **or** the population is 0, **or** `t ≥ max_ticks`: compute stats and evaluate endings (§13). So extinction and timeout end the run on the exact tick, with a final stats row.
11. If `t % prune_interval == 0`: prune the phylogeny (§12).

Once the outcome is not `RUNNING`, `step()` does nothing.

## 7. RNG and draw order

One simulation RNG stream (xoshiro128**, spec in `ARCHITECTURE.md` §4) seeded from the run seed. The world RNG (§2) is a separate stream used only at world creation.

Helpers:

- `uniform()` = `next_u32() / 4294967296.0`, in [0, 1)
- `randint(n)` = `int(floor(uniform() * n))`
- `irwin_hall()` = `((u1 + u2) + u3) + u4 - 2.0`, then `* sqrt(3.0)`. Four draws give mean 0 and variance 1. No transcendental functions.

**Initial population draws** (once, before tick 0): for each initial cell in order, one `randint` for the site, then `irwin_hall()` for each trait `p, q, h, r, s, m` (4 draws each). No other draws.

**Per-tick draws, in order:**

1. Permutation: Fisher–Yates over the living list. For `i` from `n−1` down to `1`: `j = randint(i+1)`, swap.
2. For each cell in permutation order:
   1. `u_move` (always drawn)
   2. `u_death` (always drawn)
   3. Only if the cell divides, the mutation draws for the **child**, in this order:
      - loci `0 … L−1`: one draw each
      - one draw `u` for length change; if `u` fires (§10), one draw `u2` for duplicate-vs-delete; if the duplicate branch is taken (`u2 < 0.5` and `L < L_max`), one draw for the source locus index
      - traits `p, q, h, r, s, m`: one draw each for "mutates?"; if it mutates, four draws for `irwin_hall()`

The events in §14 consume no draws. Relocation placement is deterministic.

## 8. Energy (per cell, per tick)

Let the cell's site be `c`.

```
G_nat  = 4.0 * ALK[c] * (1.0 - ALK[c])                       # natural gradient, max at the vent–ocean interface
E_nat  = k_nat * p * G_nat

sub    = min(H2[c], CO2[c])
E_pmax = k_pump * q * (1.0 - p) * sub / (km_sub + sub)       # a leaky membrane short-circuits pumping
need   = c_sub * E_pmax
take   = min(need, H2[c], CO2[c])
E_pump = E_pmax * take / need   if need > 0  else 0
H2[c] -= take ; CO2[c] -= take

up     = k_org * p * ORG[c] / (km_org + ORG[c])
take_o = min(up, ORG[c]) ; ORG[c] -= take_o
E_org  = take_o

income = (E_nat + E_pump + E_org) * (1.0 + beta_locus * n_func)

cost   = mass * (c_base + c_leak * p) + c_pump * q
       + c_heat * (h - HEAT[c]) * (h - HEAT[c])
       + c_locus * L + c_move * m
if sheltered: cost *= shelter_cost_mult

energy += income - cost
```

Resources are consumed immediately, which is why the cell order is randomised each tick.

**Design intent (verified in M3):** while the vent runs, leaky natural-gradient harvesters (high `p`, low `q`) outcompete pumpers near the interface. Raising `q` slowly pays off even when leaky. Once `q` is high, lowering `p` pays off. That gives a gradual path across the fitness valley, which stage 3 forces lineages to cross.

## 9. Growth and death

```
if energy > e_reserve:  mass += (energy - e_reserve) * growth_eff ; energy = e_reserve
if energy < 0:          mass += energy ; energy = 0               # catabolism
dead if mass < m_min                                               # starvation (no hazard check)
d = d0 + d_crowd * max(0, occ[c] - k_per_site)                     # occ[c] counts this cell
if sheltered: d *= shelter_mortality_mult
dead if u_death < d
```

A dead cell does not divide. Remove it from `occ` immediately so later cells in the permutation see the change.

"Sheltered" means `t < shelter_until`, with `t` the tick being processed.

## 10. Division and mutation

A living cell divides if `mass ≥ s_abs` and `energy ≥ div_cost`, where `div_cost = div_cost_base + div_cost_fidelity * r`, and `living + pending_births < n_max`. Here `living` = cells in the list at the start of the tick minus those that died so far this tick.

1. `energy = (energy − div_cost) * 0.5` and `mass = mass * 0.5` for both parent and child.
2. Phylogeny: `old = cell.node`; the parent gets `new_node(parent=old)` and the child gets `new_node(parent=old)`, both with `gen = old_gen + 1` and `birth_tick = t`, created parent first. The parent cell's `gen` becomes `old_gen + 1`.
3. The child copies the parent's traits, `L` and `loci`, takes the parent's site, and gets `cell_id = next_cell_id++`, `shelter_until = −1`. Only the **child** mutates, using the parent's `mu`:
   - **Loci:** for `i` in `0 … L−1`: if the bit is set and `u < mu`, clear it; if clear and `u < mu * back_mut_frac`, set it.
   - **Length:** if `u < min(1, mu * len_mut_scale)`:
     - if `u2 < 0.5` and `L < L_max`, **duplicate**: `j = randint(L)`, append a copy of bit `j` at position `L`, `L += 1`
     - else if `L > L_min`, **delete** the last locus: clear bit `L−1`, `L -= 1`
     - otherwise no change (the draws are still consumed as listed in §7)
   - **Traits:** for each of `p, q, h, r, s, m`: if `u < min(1, mu * trait_mut_scale)`, add `sigma_trait * irwin_hall()` and clamp to [0,1].
4. **Viability:** if the child's `func_frac < functional_min_frac`, the child is non-viable and is discarded. Its `cell_id` and phylogeny node stay used; the node is pruned later. The parent still halves.
5. The child is appended to pending births. It is processed from the next tick.

## 11. Movement

If `u_move < move_prob * m`, score the current site and the four neighbours in the order **N, E, S, W** (skipping out-of-bounds). The score uses this cell's traits and the current fields, without consuming anything:

```
score = k_nat*p*G_nat + k_pump*q*(1-p)*sub/(km_sub+sub) + k_org*p*ORG/(km_org+ORG) - c_heat*(h-HEAT)*(h-HEAT)
```

Evaluate left to right, as in §8: `((t_nat + t_pump) + t_org) − (c_heat*(h−HEAT))*(h−HEAT)`.

Move to the highest score that is **strictly greater** than the current site's; ties keep the earlier in order. Update `occ`.

## 12. Phylogeny

- Store nodes in arrays: `parent`, `birth_tick`, `gen`, plus a `name` map. Node `0` is the synthetic root. Ids increase and are never reused.
- Each node also records a snapshot of its cell at birth (traits `p…m`, `L`, `n_func`; the child's snapshot is taken after mutation). It is used only for the LUCA card and `summary.json`, and isn't part of the state hash.
- **Prune** (every `prune_interval` ticks, and before export): mark every living cell's node, every named node, and all their ancestors. Delete unmarked nodes. Then collapse unary internal nodes that are neither named nor a living cell's current node, by re-linking the child to the grandparent. Branch length is preserved implicitly through `gen`. Iterate in ascending id order.
- **MRCA** of a set of nodes: walk ancestors of the lowest-id node, then intersect upward. Use it for "Name clade" and for the LUCA reveal.
- **Newick export:** children sorted by ascending id. Leaf label `c<cell_id>` (a living cell's node is always a leaf; if it is also named, the leaf keeps `c<cell_id>`). Any other node gets its clade name if named, otherwise no label. In names, whitespace and `()[]':;,` are replaced by `_`. Branch length = `gen(child) − gen(parent)`. The root has no length. End with `;`.

## 13. Stats, checks and endings (every `check_interval` ticks)

Stats: `pop`, `median_gen`, mean and median of `p q h r s m L`, `mean_func_frac`, births and deaths since the last check, and the count of named clades. Medians come from sorting; for an even count, `(a + b) / 2.0`. Means are a left-to-right sum over the living list divided by `pop`. With `pop = 0`, all means and medians are 0. Stage and vent are taken at the new `t` (after the increment).

Evaluated in this order, stopping at the first ending:

- **Extinction:** `pop == 0`, which ends the run immediately.
- **Error catastrophe:** `mean_func_frac < err_cat_frac` for `err_cat_checks` consecutive checks (`err_cat_count` resets to 0 on any check where it doesn't hold).
- **LUCA criteria** (only when vent is off, i.e. `vent_strength(t) == 0`): `pop ≥ min_pop`, `median p ≤ max_p`, `median q ≥ min_q`, `median L ≥ min_L`, `mean_func_frac ≥ min_func_frac`.
  - If the criteria hold and `streak_start` is unset, set `streak_start = floor(median_gen)` (an integer, so it fits the i64 state; −1 means unset).
  - If they fail, unset `streak_start`.
  - **Win** when `median_gen − streak_start ≥ luca_generations`. Then compute the MRCA of all living cells' nodes, which is the player's LUCA.
- **Timeout:** `t ≥ max_ticks`.

## 14. Player events (applied at step 1 of the tick)

| Type | Payload | Validation | Effect |
|---|---|---|---|
| `SHELTER` | `cell_ids[]` | cooldown free | For listed living cells: `shelter_until = t + shelter_duration`. Starts the cooldown. |
| `RELOCATE` | `cell_ids[]` (≤ `relocate_max`), `x`, `y` | cooldown free; target in bounds | Living listed cells, in ascending `cell_id`, are placed around the target using the fixed offset list and fill rule in `ARCHITECTURE.md` §7. |
| `STRESS` | `x`, `y` | cooldown free | Adds a heat-stress zone active for ticks `[t, t + stress_duration)`. |
| `NAME_CLADE` | `cell_ids[]`, `name` | `named < max_named_clades`; name 1–24 chars | MRCA of the listed living cells' nodes gets `name`. |

Dead or unknown `cell_ids` are ignored, and duplicates count once. An event with zero valid cells is rejected. Sheltered children do not inherit shelter.

- A rejected event changes nothing, including cooldowns. Cooldowns start at `t + <type>_cooldown`; an event is allowed when `t ≥` that tick (initially 0).
- `RELOCATE` is rejected if it lists more than `relocate_max` distinct ids (living or not). If the offset list runs out (only possible near a corner), the remaining cells stay put.
- `NAME_CLADE` naming an already-named node replaces the name; the cap counts named nodes, so at the cap even a rename is rejected. Named nodes are never pruned.
- A malformed payload (wrong types, missing keys) or unknown type is rejected.

## 15. Parameters (`game/data/params.json`, defaults)

Values are the M3-tuned defaults (17/10/2026). The original values and the evidence for each change are in `docs/TUNING_LOG.md`.

| Group | Key | Default | Meaning |
|---|---|---|---|
| world | `grid_w`, `grid_h` | 64, 64 | grid size |
| | `vent_x0`, `vent_x1` | 24, 40 | vent span on the bottom row |
| | `world_seed` | 20261006 | mineral layout seed |
| | `mineral_density` | 0.05 | fraction of mineral sites |
| | `warmup_ticks` | 20000 | build-time field warm-up |
| fields | `D_h2`, `D_co2` | 0.20, 0.20 | diffusion |
| | `D_alk`, `D_heat`, `D_org` | 0.24, 0.20, 0.05 | diffusion |
| | `h2_vent`, `h2_seep` | 0.6, 0.4 | H₂ at vent / floor seep |
| | `co2_ocean` | 1.0 | CO₂ at ocean boundary |
| | `alk_vent`, `heat_vent` | 1.0, 1.0 | vent outputs at v = 1 |
| | `alk_decay`, `heat_loss`, `org_decay` | 0.004, 0.001, 0.002 | interior sinks |
| | `k_abio` | 0.002 | abiotic organics synthesis |
| | `heat_cap` | 1.5 | heat ceiling under stress |
| schedule | `stage1_end`, `stage2_end` | 3000, 8000 | stage boundaries |
| | `flicker_period`, `flicker_amp` | 400, 0.4 | stage-2 square wave |
| | `wane_ticks` | 1500 | stage-3 linear decline |
| | `max_ticks` | 60000 | timeout |
| cells | `n_init`, `n_max`, `k_per_site` | 100, 3000, 3 | population |
| | `seed_gnat_min` | 0.6 | initial placement threshold |
| | `init_p … init_m` | 0.8, 0.1, 0.6, 0.3, 0.5, 0.2 | initial traits |
| | `sigma_init` | 0.05 | initial trait jitter |
| | `L_init`, `L_min`, `L_max` | 8, 4, 62 | genome length |
| | `s_min`, `s_max` | 1.5, 4.0 | division size range |
| energy | `k_nat`, `k_pump`, `k_org` | 0.08, 0.20, 0.05 | income rates |
| | `km_sub`, `km_org`, `c_sub` | 0.2, 0.3, 0.02 | Monod constants, substrate per energy |
| | `beta_locus` | 0.2 | income bonus per functional locus |
| | `c_base`, `c_leak`, `c_pump` | 0.010, 0.020, 0.10 | upkeep |
| | `c_heat`, `c_locus`, `c_move` | 0.05, 0.002, 0.004 | upkeep |
| | `e_reserve`, `growth_eff` | 1.0, 0.5 | storage, conversion |
| | `div_cost_base`, `div_cost_fidelity` | 0.3, 0.1 | division cost |
| | `m_min` | 0.3 | starvation mass |
| | `d0`, `d_crowd` | 0.0005, 0.01 | hazard |
| | `move_prob` | 0.2 | max move chance per tick |
| mutation | `mu_max`, `mu_min` | 0.01, 0.0005 | per-locus error at r = 0 / 1 |
| | `back_mut_frac` | 0.1 | repair relative to break |
| | `len_mut_scale`, `trait_mut_scale` | 4.0, 30.0 | rates relative to mu |
| | `sigma_trait` | 0.05 | trait step size |
| | `functional_min_frac` | 0.3 | offspring viability; must sit below `err_cat_frac` or error catastrophe is unreachable |
| checks | `check_interval`, `prune_interval` | 50, 1000 | cadence |
| | `min_pop`, `max_p`, `min_q`, `min_L`, `min_func_frac` | 200, 0.2, 0.6, 16, 0.9 | LUCA criteria |
| | `luca_generations` | 100 | streak length |
| | `err_cat_frac`, `err_cat_checks` | 0.5, 20 | error catastrophe |
| player | `shelter_cooldown`, `shelter_duration` | 500, 300 | |
| | `shelter_mortality_mult`, `shelter_cost_mult` | 0.1, 0.5 | |
| | `relocate_cooldown`, `relocate_max` | 800, 50 | |
| | `stress_cooldown`, `stress_duration` | 600, 200 | |
| | `stress_radius`, `stress_heat_rate` | 6, 0.05 | |
| | `max_named_clades` | 8 | |

## 16. References (for ending cards and posts; verify before quoting publicly)

- Martin W, Russell MJ (2007). On the origin of biochemistry at an alkaline hydrothermal vent. *Phil Trans R Soc B* 362:1887–1925.
- Lane N, Martin WF (2012). The origin of membrane bioenergetics. *Cell* 151:1406–1416.
- Sojo V, Pomiankowski A, Lane N (2014). A bioenergetic basis for membrane divergence in archaea and bacteria. *PLoS Biology* 12(8):e1001926.
- Weiss MC et al. (2016). The physiology and habitat of the last universal common ancestor. *Nature Microbiology* 1:16116.
- Moody ERR et al. (2024). The nature of the last universal common ancestor and its impact on the early Earth system. *Nature Ecology & Evolution*.
- Eigen M (1971). Selforganization of matter and the evolution of biological macromolecules. *Naturwissenschaften* 58:465–523.
- Blackman D, Vigna S (2021). Scrambled linear pseudorandom number generators. *ACM Trans Math Softw* 47(4).
