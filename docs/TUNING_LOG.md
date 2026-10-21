# Tuning log — M3

Every parameter change made while tuning, with the numbers that motivated it. Parameters change only in `game/data/params.json` (no model-equation changes in M3).

**How targets are measured.** `python -m primordium_sim.tuning --seeds 1:50 --jobs 30 --out runs/tuning/<tag>` runs four suites per seed and writes `results.csv`, `targets.json` and one trajectory per run. Plots: `sim/notebooks/01_tuning.ipynb`.

| # | Target (MILESTONES M3) | Suite | Pass if |
|---|---|---|---|
| 1 | Extinction before stage 3 | autopilot | < 10% of seeds |
| 2 | LUCA win rate | autopilot | 10–35% |
| 3 | Mean `p` > 0.5 at tick 3,000 | autopilot | ≥ 80% of seeds |
| 4 | Pump knockout (`init_q = 0`, `trait_mut_scale = 0`) | knockout | ≥ 95% extinct in stage 3 |
| 5 | Error threshold (`init_r = 0`, `L_init = 40`) | errthresh | ≥ 80% error catastrophe |
| 6 | Shelter the 50 highest-`q` cells whenever possible from tick 6,000 | shelter | win rate ≥ autopilot + 10 pp |

Target 6 policy detail: `q` clamps at 1.0, so after the crossing most cells tie on `q`. Ties go to the **youngest** cells (highest `cell_id`); approved by Eric on 17/10/2026 after scan 8 showed the oldest-first tie-break re-shelters the same near-immortal ancestral cells indefinitely. Scans 1–8 used oldest-first.

Exploratory scans use 8 seeds and stop at tick 20,000 (`--set max_ticks=20000`); only 50-seed runs count for acceptance.

---

## 2026-10-07 — Starting point (defaults from SIM_MODEL §15)

Seed 1, full run: TIMEOUT at 60,000. The valley crossing works (median `p` 0.8 → 0.0, `q` 0.1 → 1.0 after vent-off) but LUCA never qualifies: mean func_frac stays at 0.52–0.57 and median `L` at 14 (needs 0.9 and 16).

**Diagnosis.** Non-viable children (func_frac < `functional_min_frac` = 0.5) are discarded, so every living cell has func_frac ≥ 0.5. Loci then decay to that floor: per-locus selection (~3–4% income per locus at `beta_locus` 0.03) is weaker than the per-locus error rate (`mu` ≈ 0.035 at `r` 0.3), and populations of ~350 let Muller's ratchet click. Two consequences:
- LUCA's `min_func_frac` 0.9 is out of reach.
- Target 5 is impossible as specified: error catastrophe needs mean func_frac < `err_cat_frac` = 0.5, which the floor rules out. `functional_min_frac` must sit below `err_cat_frac`.

## Scan 1 — single levers (8 seeds, ≤ 20,000 ticks; partial, S1–S5 stopped early)

| Variant | Final mean func_frac (autopilot) | Note |
|---|---|---|
| S1 `beta_locus` 0.1 | 0.56 (1 seed) | |
| S2 `mu_max` 0.02 | 0.53–0.58 | 4/8 extinct: trait mutation scales with `mu`, so `q` evolved too slowly to cross before vent-off |
| S3 `div_cost_fidelity` 0.1 | 0.54–0.56 | `r` stays ~0.2–0.4 |
| S4 `back_mut_frac` 0.5 | 0.58–0.69 | |
| S5 `beta_locus` 0.1 + `mu_max` 0.02 + `div_cost_fidelity` 0.2 | 0.56–0.70 | |
| S6 = S5 + `functional_min_frac` 0.3 | 0.47–0.67 | 2/4 autopilot runs hit ERROR_CATASTROPHE |

No single lever is enough; func_frac tracks the viability floor. Next: lower `mu_max` and raise `beta_locus` together, raise `trait_mut_scale` to keep trait evolution at pace, and drop the floor below `err_cat_frac`.

## Baseline — defaults, 50 seeds, full length (`runs/tuning/00_baseline`)

| Target | Value | Pass |
|---|---|---|
| 1 Extinct before stage 3 | 0% | ✅ |
| 2 Win rate | 0% (98% TIMEOUT, 2% EXTINCTION) | ❌ |
| 3 Mean `p` > 0.5 at 3,000 | 100% | ✅ |
| 4 Knockout extinct in stage 3 | 100% | ✅ |
| 5 Error-threshold control → err. catastrophe | 0% (100% TIMEOUT; median func_frac 0.52) | ❌ |
| 6 Shelter gain | 0 pp | ❌ |

## Scan 2 — joint levers, all with `functional_min_frac` 0.3 (8 seeds, ≤ 30,000 ticks)

| Variant | Autopilot func_frac | Autopilot `L` | Autopilot `r` | Error-threshold control |
|---|---|---|---|---|
| T1 `mu_max` 0.01, `beta_locus` 0.1, `trait_mut_scale` 30 | 0.60–0.75 | 9–13 | 0.1–0.4 | 8/8 ERROR_CATASTROPHE |
| T2 as T1 with `beta_locus` 0.2 | 0.60–0.85 | 10–15 | 0.3–0.7 | 8/8 |
| T3 `mu_max` 0.015, `beta_locus` 0.1, `trait_mut_scale` 20 | 0.48–0.79 | 9–14 | 0.2–0.6 | 8/8 |
| T4 = T1 + `back_mut_frac` 0.3 | 0.66–0.90 | 8–19 | 0.1–0.4 | 6/8 |
| T5 = T1 + `len_mut_scale` 5 | 0.56–0.79 | 10–17 | 0.1–0.5 | 8/8 |

All autopilot runs survived to 30,000 with `q` ≈ 1 and `p` ≈ 0; none met the LUCA criteria. Two open problems: (A) genome quality short of func_frac 0.9 and `L` 16; (B) every seed crosses the valley, so once (A) is solved the win rate would be near 100% and shelter would have nothing to rescue.

## Scan 3 — genome quality (U) and bottleneck (V) on T2 + `div_cost_fidelity` 0.1 (8 seeds, ≤ 40,000 ticks)

| Variant | Autopilot func_frac | Median `L` | `r` | Notes |
|---|---|---|---|---|
| U1 = T2 + `div_cost_fidelity` 0.1 | 0.65–0.85 | 11–21 | 0.25–0.75 | control 8/8 err. cat. |
| U2 = U1 + `len_mut_scale` 4 | 0.69–0.90 | 10–24 | 0.47–0.94 | control 8/8 |
| U3 = U1 + `mu_min` 0.0001 | 0.71–0.95 | 11–18 | 0.35–0.92 | control 8/8 |
| U4 `mu_max` 0.008, `trait_mut_scale` 40, `len_mut_scale` 4 | 0.64–0.89 | 9–21 | 0.35–0.84 | control only 4/8 |
| U5 = U2 with `beta_locus` 0.3 | 0.70–0.90 | 12–27 | 0.40–0.90 | control 8/8; first LUCA streak (seed 8) |
| V1 = U1 + `wane_ticks` 1500 | 0.60–0.89 | 10–17 | | no extinctions |
| V2 = U1 + `trait_mut_scale` 15 | 0.70–0.91 | 12–17 | | no extinctions |
| V3 = U1 + `c_pump` 0.02 | 0.64–0.83 | 9–20 | | no extinctions |

(A) is close: `len_mut_scale` 4 and cheap fidelity get `L` past 16 and `r` towards 0.9. (B) is untouched: no variant produced a single stage-3 extinction. Why: while leaky (`p` ≈ 0.8), the pump still nets about `k_pump·(1−p)·sub/(km_sub+sub)` ≈ 0.024 per unit `q` against `c_pump` 0.01, so `q` rises in every seed before vent-off. Next: raise `c_pump` so pumping roughly breaks even while leaky, putting the crossing inside the wane.

## Scan 4 — pump cost on the U2 base (8 seeds, ≤ 40,000 ticks, autopilot + shelter)

| Variant | Autopilot outcomes | Shelter outcomes | Mean `p` > 0.5 at 3,000 |
|---|---|---|---|
| W1 `c_pump` 0.03 | 8 TIMEOUT | 8 TIMEOUT | 62% |
| W2 `c_pump` 0.04 | 8 TIMEOUT | 8 TIMEOUT | 62% |
| W3 `c_pump` 0.025, `wane_ticks` 1500 | 8 TIMEOUT | 8 TIMEOUT | 38% |
| W4 `c_pump` 0.03, `wane_ticks` 1500 | 8 TIMEOUT | 8 TIMEOUT | 62% |
| W5 `c_pump` 0.035 | 1 WIN (tick 15,350), 7 TIMEOUT | 1 WIN, 7 TIMEOUT | 75% |

First wins. Still no stage-3 extinctions. Trajectories show why: with `beta_locus` 0.2 the income multiplier `(1 + beta·n_func)` is ≈ 2.6, populations sit at `n_max` (3,000) from tick ~3,000, and the leaky pump payoff is amplified too (≈ 0.06 per unit `q`), so mean `q` is already 0.4–0.8 at vent-off. Pump cost must exceed the amplified payoff while leaky; `k_nat` may need to drop to keep stage-1/2 populations off the cap (which also slows runs and blunts selection).

## Scan 5 — pump cost above the amplified leaky payoff (U2 base; 8 seeds, ≤ 40,000 ticks)

| Variant | Autopilot WIN | Shelter WIN | Mean `p` > 0.5 at 3,000 | Stage-3 extinctions |
|---|---|---|---|---|
| X1 `c_pump` 0.06 | 2/8 | 0/8 | 88% | 0 |
| X2 `c_pump` 0.08 | 2/8 | 1/8 | 100% | 0 |
| X3 `c_pump` 0.06, `k_nat` 0.05 | 1/8 | 1/8 | 75% | 0 |
| X4 `c_pump` 0.08, `k_nat` 0.05 | 4/8 | 4/8 | 100% | 0 |
| X5 `c_pump` 0.10 | 5/8 | 5/8 | 100% | 0 |
| X6 `c_pump` 0.07, `k_nat` 0.06 | 3/8 | 2/8 | 88% | 0 |

Raising `c_pump` keeps mean `q` ≈ 0.2 until vent-off (target 3 now passes comfortably), and LUCA is reachable (wins at ticks 16,000–40,000; the rest TIMEOUT with func_frac 0.7–0.9). But every seed still survives stage 3, so wins vs non-wins are decided by genome quality, which shelter can't affect (gain −25 to 0 pp). Trajectories show why: after vent-off, the alkalinity already in the water decays slowly (`alk_decay` 0.0005, half-life ~1,400 ticks), so leaky cells keep a fading gradient for ~2,000 more ticks; populations fall to 220–440 and recover as `q` rises 0.2 → 1.0 and `p` falls. The bottleneck needs to be sharper: shorter wane and/or faster ALK decay (the latter changes warm-up, so those variants use recompiled params).

## Scan 6 — sharper bottleneck on the X5 base (8 seeds, ≤ 40,000 ticks)

`alk_decay` changes the warm-up, so Y3–Y6 use params recompiled with `tools/build_params.py --set alk_decay=…`. Faster decay also narrows the stage-1 habitable band (sites with `G_nat` ≥ 0.6: 1,470 at 0.0005, 412 at 0.002, 256 at 0.004).

| Variant | Autopilot W / X / T | Shelter W / X / T | Shelter gain |
|---|---|---|---|
| Y1 `wane_ticks` 1500 | 6 / 0 / 2 | 4 / 0 / 4 | −25 pp |
| Y2 `wane_ticks` 1000 | 5 / 0 / 3 | 3 / 0 / 5 | −25 pp |
| Y3 `alk_decay` 0.002 | 5 / 0 / 3 | 5 / 1 / 2 | 0 |
| Y4 `alk_decay` 0.002, `wane_ticks` 1500 | 2 / 1 / 5 | 5 / 2 / 1 | +37.5 pp |
| Y5 `alk_decay` 0.004 | 1 / 2 / 5 | 1 / 1 / 6 | 0 |
| Y6 `alk_decay` 0.004, `wane_ticks` 1500 | 1 / 2 / 5 | 2 / 2 / 4 | +12.5 pp |

(W = WIN, X = EXTINCTION in stage 3, T = TIMEOUT.) Faster ALK decay produces the first stage-3 extinctions; a shorter wane alone doesn't. Non-winning survivors keep lengthening their genomes (median `L` 28–43) until func_frac falls to 0.7–0.85 and stalls — an error-threshold failure that caps P(win | survive). With 8 seeds the shelter gain is noise (SE ≈ 20 pp); shelter can only add wins by rescuing extinctions, so it needs more extinctions, a higher P(win | survive) and a stronger shelter effect.

## Scan 7 — length restraint + stronger shelter (12 seeds, full length to 60,000)

Base: X5 overrides. "Strong shelter" = `shelter_mortality_mult` 0.1, `shelter_cost_mult` 0.5.

| Variant | Params file | Autopilot W / X / T | Shelter W / X / T | Win rate | Shelter gain |
|---|---|---|---|---|---|
| Z1 `wane_ticks` 1500, `c_locus` 0.002 | ALK 0.004 | 3 / 9 / 0 | 4 / 8 / 0 | 25% | +8 pp |
| Z2 `c_locus` 0.002, strong shelter | ALK 0.004 | 5 / 7 / 0 | 6 / 5 / 1 | 42% | +8 pp |
| Z3 `wane_ticks` 1500, `c_locus` 0.002, strong shelter | ALK 0.004 | 3 / 9 / 0 | 4 / 6 / 2 | 25% | +8 pp |
| Z4 `c_locus` 0.004, strong shelter | ALK 0.004 | 0 / 12 / 0 | 1 / 11 / 0 | 0% | +8 pp |
| Z5 `wane_ticks` 1500, `c_locus` 0.002, strong shelter | ALK 0.002 | 7 / 4 / 1 | 7 / 2 / 3 | 58% | 0 |
| Z6 `wane_ticks` 1000, `c_locus` 0.002, strong shelter | ALK 0.004 | 3 / 9 / 0 | 3 / 7 / 2 | 25% | 0 |

`c_locus` 0.002 ends the genome-length runaway: survivors now almost always win (wins at ticks 13,000–57,000). Win rate ≈ survival rate, 25% in Z1/Z3/Z6. Shelter cuts extinctions a little but rescued seeds sometimes TIMEOUT. With a 50-seed SE of ~9 pp on the difference, target 6 needs a true effect near 20 pp, i.e. shelter must rescue about a third of would-be extinctions. Next: continuous shelter (`shelter_duration` = cooldown 500) and stronger cost relief.

## Scan 8 — continuous shelter, oldest-first tie-break (16 seeds, full length)

Base: X5 overrides + `c_locus` 0.002, ALK 0.004 params. Shelter variants use `shelter_duration` 500 (= cooldown, so shelter is continuous).

| Variant | Autopilot W / X / T | Shelter W / X / T / E | Win rate | Shelter gain |
|---|---|---|---|---|
| S1 `wane_ticks` 1500, mort 0.1, cost 0.5 | 3 / 13 / 0 | 4 / 0 / 12 / 0 | 19% | +6 pp |
| S2 `wane_ticks` 1500, mort 0.1, cost 0.3 | 3 / 13 / 0 | 2 / 0 / 14 / 0 | 19% | −6 pp |
| S3 `wane_ticks` 1500, mort 0.05, cost 0.2 | 3 / 13 / 0 | 1 / 0 / 15 / 0 | 19% | −12.5 pp |
| S4 `wane_ticks` 3000, mort 0.1, cost 0.3 | 6 / 10 / 0 | 3 / 1 / 11 / 1 | 38% | −19 pp |
| S5 `wane_ticks` 2000, mort 0.1, cost 0.3 | 4 / 11 / 1 | 4 / 0 / 12 / 0 | 25% | 0 |

(E = ERROR_CATASTROPHE.) Continuous shelter prevents nearly every stage-3 extinction, but rescued seeds, and seeds autopilot wins (seed 2), then TIMEOUT with func_frac 0.76–0.86. Stronger shelter is worse. Cause: `q` clamps at 1.0, so after the crossing the top-50-by-`q` set is decided by the tie-break; lowest `cell_id` first re-shelters the same oldest cells every cooldown. At mortality ×0.1 they are near-immortal and keep reseeding the population with ancestral genomes, blocking purifying selection. Eric approved a youngest-first tie-break (17/10/2026); it is the harness default from scan 9 on.

## Scan 9 — shelter with the youngest-first tie-break (16 seeds, full length)

Same base as scan 8; autopilot rows reused from scan 8 (shelter params don't affect autopilot).

| Variant | Shelter params (mort / cost / duration) | Autopilot W / X / T | Shelter W / X / T / E | Win rate | Shelter gain | Median shelter win tick |
|---|---|---|---|---|---|---|
| R1 `wane_ticks` 1500 | 0.1 / 0.5 / 500 | 3 / 13 / 0 | 8 / 3 / 5 / 0 | 19% | +31 pp | 25,025 |
| R2 `wane_ticks` 1500 | 0.1 / 0.3 / 500 | 3 / 13 / 0 | 11 / 2 / 2 / 1 | 19% | +50 pp | 31,000 |
| **R3 `wane_ticks` 1500** | **0.1 / 0.5 / 300** | 3 / 13 / 0 | 10 / 5 / 1 / 0 | 19% | **+44 pp** | 28,975 |
| R4 `wane_ticks` 1500 | 0.25 / 0.8 / 300 (defaults) | 3 / 13 / 0 | 5 / 10 / 1 / 0 | 19% | +12.5 pp | 28,650 |
| R5 `wane_ticks` 3000 | 0.1 / 0.3 / 500 | 6 / 10 / 0 | 8 / 1 / 7 / 0 | 38% | +12.5 pp | 35,775 |
| R6 `wane_ticks` 2000 | 0.1 / 0.3 / 500 | 4 / 11 / 1 | 7 / 2 / 7 / 0 | 25% | +19 pp | 28,750 |

The youngest-first tie-break removes the drag: shelter now converts rescued seeds into wins. Default shelter strength (R4) only just clears 10 pp on 16 seeds, too close given SE ≈ 14 pp. Continuous shelter (duration 500) leaves more TIMEOUTs than intermittent (300 of every 500 ticks), consistent with protection that is blind to genome quality relaxing purifying selection (cf. Shreesha & Levin 2023, *Entropy* 25:131, where cellular competency masks structural-genome quality).

**Candidate = R3:** base overrides + `wane_ticks` 1500, `alk_decay` 0.004, `shelter_mortality_mult` 0.1, `shelter_cost_mult` 0.5 (`shelter_duration` stays 300). Written to `params.json` for the 50-seed acceptance run.

## Acceptance run 10 — candidate R3, 50 seeds (`runs/tuning/10_acceptance`)

| Target | Value | Pass |
|---|---|---|
| 1 Extinct before stage 3 | 0% | ✅ |
| 2 Win rate | 34% (W 17 / X 29 / T 4) | ✅ (near the 35% ceiling) |
| 3 Mean `p` > 0.5 at 3,000 | 100% | ✅ |
| 4 Knockout extinct in stage 3 | 100% | ✅ |
| 5 Error-threshold control → err. catastrophe | 16% (T 39 / E 8 / W 3) | ❌ |
| 6 Shelter gain | +18 pp (shelter W 26 / X 19 / T 5) | ✅ |

Target 5 fails because the control escapes: with cheap fidelity (`div_cost_fidelity` 0.1) and fast trait evolution (`trait_mut_scale` 30), `r` climbs from 0 to ~0.4 by tick 5,000; mean func_frac bottoms out at ~0.51, just above `err_cat_frac` 0.5, and recovers to ~0.8 with `r` → 1.

**Threshold replay.** `err_cat_frac` and `err_cat_checks` are read only by the ending check (no draws, no feedback), so outcomes under other thresholds follow exactly from the run-10 trajectories:

| `err_cat_frac` | checks | Control err. cat. | Autopilot W / X / T / E | Shelter W / X / T / E | Gain |
|---|---|---|---|---|---|
| 0.50 | 20 | 16% | 17 / 29 / 4 / 0 | 26 / 19 / 5 / 0 | +18 |
| 0.55 | 20 | 84% | 17 / 29 / 4 / 0 | 26 / 19 / 5 / 0 | +18 |
| **0.60** | **20** | **100%** | 17 / 29 / 4 / 0 | 26 / 19 / 4 / 1 | +18 |
| 0.65 | 20 | 100% | 17 / 28 / 4 / 1 | 25 / 19 / 2 / 4 | +16 |
| 0.70 | 20 | 100% | 15 / 24 / 1 / 10 | 22 / 16 / 1 / 11 | +14 |

Chosen: `err_cat_frac` 0.6 (100% control, 1 of 100 normal-play runs reclassified). Run 11 repeats the full 50-seed acceptance with this value in `params.json`.

## Acceptance run 11 — final params, 50 seeds (`runs/tuning/11_acceptance`) ✅

`params.compiled.json` sha256 `b3219284…7ab6e`; shelter tie-break youngest; wall time 15.5 min on 30 workers.

| Target | Value | Pass |
|---|---|---|
| 1 Extinct before stage 3 | 0% | ✅ |
| 2 Win rate | 34% (W 17 / X 29 / T 4) | ✅ |
| 3 Mean `p` > 0.5 at 3,000 | 100% | ✅ |
| 4 Knockout extinct in stage 3 | 100% | ✅ |
| 5 Error-threshold control → err. catastrophe | 100% | ✅ |
| 6 Shelter gain | +18 pp (shelter W 26 / X 19 / T 4 / E 1) | ✅ |

Outcomes match the run-10 threshold replay exactly. Notebook `01_tuning.ipynb` reads `runs/tuning/final` → `11_acceptance`. To reproduce: `cd sim && uv run python -m primordium_sim.tuning --seeds 1:50 --jobs 30 --out ../runs/tuning/11_acceptance`.

**Caveats for M4/M5.** The win rate sits 1 pp under the 35% ceiling (50-seed SE ≈ 7 pp), so treat it as "upper end of range". Winners are the seeds whose mean `q` rises during stage 2; losers are still leaky (`p` ≈ 0.9) at vent-off, which is the intended valley-crossing story.

### Final changes from the SIM_MODEL §15 starting values

| Key | Start | Final |
|---|---|---|
| `alk_decay` | 0.0005 | 0.004 |
| `wane_ticks` | 3000 | 1500 |
| `beta_locus` | 0.03 | 0.2 |
| `c_pump` | 0.010 | 0.10 |
| `c_locus` | 0.0005 | 0.002 |
| `div_cost_fidelity` | 0.5 | 0.1 |
| `mu_max` | 0.05 | 0.01 |
| `len_mut_scale` | 2.0 | 4.0 |
| `trait_mut_scale` | 10.0 | 30.0 |
| `functional_min_frac` | 0.5 | 0.3 |
| `err_cat_frac` | 0.5 | 0.6 |
| `shelter_mortality_mult` | 0.25 | 0.1 |
| `shelter_cost_mult` | 0.8 | 0.5 |

## Mutator presets (M5, MVP_SPEC §12.3) — autopilot win rate vs the default

Default on the same seeds: 18.75% (3/16, seeds 1–16 of run 11) and 34% (17/50, run 11). Target: above 0 and below the default. Mutators override only non-warm-up keys, so every run uses the shipped compiled params.

| Round | Mutator | Overrides | Seeds | Win rate | Notes |
|---|---|---|---|---|---|
| 1 | Fast collapse | `wane_ticks` 800 | 16 | 12.5% | ✅ |
| 1 | Crowded vent | `k_per_site` 2 | 16 | 12.5% | ✅ |
| 1 | Sloppy copiers | `mu_max` 0.015 | 16 | 50% | ❌ easier: trait mutation scales with `mu`, so sloppier copying also sped up the valley crossing |
| 1 | Lean times | `beta_locus` 0.15 | 16 | 0% | ❌ unwinnable |
| 2 | Sloppy A | `mu_max` 0.015, `trait_mut_scale` 20 | 16 | 31% | still easier |
| 2 | Sloppy B | `mu_max` 0.02, `trait_mut_scale` 15 | 16 | 18.75% | 37.5% error catastrophe |
| 2 | Lean | `beta_locus` 0.17 / 0.18 | 16 | 18.75% / 18.75% | not below at 16 seeds |
| 3 | Sloppy C / D | `mu_max` 0.025 + `trait_mut_scale` 12 / 0.02 + 12 | 15 / 14 (stopped) | 0% | ~80% error catastrophe |
| 3 | Lean | `beta_locus` 0.16 | 16 | 0% | cliff between 0.16 and 0.17 |
| 4 | **Sloppy copiers** | `mu_max` 0.02, `trait_mut_scale` 15 | 50 | **14%** | ✅ (17 → 7 wins of 50) |
| 4 | **Lean times** | `beta_locus` 0.17 | 50 | **16%** | ✅ (17 → 8 of 50); note the cliff just below |
| 4 | **Fast collapse** | `wane_ticks` 800 | 50 | **24%** | ✅ (17 → 12 of 50); the mildest preset |
| 4 | **Crowded vent** | `k_per_site` 2 | 50 | **16%** | ✅ (17 → 8 of 50) |

No shelter has no parameter overrides; it removes the strongest lever (shelter policy 52% vs autopilot 34% on 50 seeds, run 11).

## Run score weights (M10, MVP_SPEC §12.4) — 50-seed autopilot sweep, 19/10/2026

`make sweep SEEDS=1:50` with the shipped params (no player events), scored with `tools/score.py runs/sweep`. 17 WIN, 4 TIMEOUT, 29 EXTINCTION (34% win rate, as in run 11). The vent is off at tick 9,500, so `after` = end tick − 9,500. Autopilot has no actions and no bets, so every non-extinct run gets the full 300 for minimal hand and 0 for bets.

WIN ticks after vent off (`after`), sorted: 4200, 5900, 9400, 9750, 12950, 14300, 15850, 17250, 17750, 20300, 27400, 30550, 31600, 34550, 35200, 43300, 43850 (median 17,750).

| Constant | First proposal | Problem on the sweep | Final |
|---|---|---|---|
| `SPEED_SPAN` | 10,000 | Only 4 of 17 wins scored any speed points (290, 205, 30, 13); the rest got 0 | **40,000**: 15 of 17 wins score 60–448, the slowest two (≥ 43,300) score 0 |
| `FAST_LUCA_TICKS` | 3,000 | No autopilot win qualifies (fastest is 4,200) | **10,000**: the fastest quarter of autopilot wins (4 of 17) qualify, so a player's help can earn it |

Scores with the final constants (WIN only; non-WIN is 600 for TIMEOUT and 0 for EXTINCTION):

| Part | Range over the 17 wins |
|---|---|
| Outcome | 1000 (all) |
| LUCA speed | 0–448 |
| Minimal hand | 300 (all; autopilot takes no actions) |
| LUCA quality | 150–200 (`n_func/L` 0.75–1.0) |
| Total | about 1,450–1,933 (seed 31: 1,933) |

Speed now spreads winning runs by up to 448 points, and quality by up to 50. Minimal hand and bets only vary in played runs. A player who wins with ≥ 5 actions gives up the full 300 for minimal hand, which is roughly the value of a fast win over a slow one. The other constants (outcome bases, the 500/300/60/200 maxima, Hands off ≤ 3 actions, Rescue payout ≥ 95) are unchanged from the draft. Eric to approve.

Check: on seed 31 the game's own score (exported `summary.json`), `tools/score.py` on that file, and `tools/score.py` on the Python run all give 1,933 with hands_off, no_shelter and fast_luca. The LUCA node (130324, L 14, n_func 13) matches between game and Python.

## Vent maps (M11, MILESTONES) — 50-seed autopilot sweep per map, 21/10/2026

Each map's shipped compiled params (`game/data/params.<id>.compiled.json`, built from `maps.json` as drafted), seeds 1–50, autopilot suite: `cd sim && uv run python -m primordium_sim.tuning --seeds 1:50 --suites autopilot --params ../game/data/params.<id>.compiled.json --out ../runs/maps/r1_<id>`. Targets (M3 core): extinction before stage 3 < 10%, win rate 10–35%. The default row is the M10 sweep (`make sweep SEEDS=1:50`), which matches run 11.

| Map | Overrides | Compiled sha256 | W / X / T / E | Extinct before stage 3 | Win rate | Median WIN end tick | Pass |
|---|---|---|---|---|---|---|---|
| Default vent | none | `b3219284…7ab6e` | 17 / 29 / 4 / 0 | 0% | 34% | 27,250 | ✅ |
| Narrow vent | `vent_x0` 28, `vent_x1` 36 | `b8f970d8…0bf3d0` | 12 / 36 / 1 / 1 | 0% | 24% | 20,700 | ✅ |
| Mineral-rich | `world_seed` 20261021, `mineral_density` 0.1 | `1fde6d06…3c64b4` | 16 / 32 / 1 / 1 | 0% | 32% | 24,600 | ✅ |
| Restless | `flicker_period` 200, `flicker_amp` 0.6 | `de86de3e…1abb28` | 10 / 38 / 1 / 1 | 0% | 20% | 25,500 | ✅ |

All three pass on the first round, so `maps.json` keeps the drafted values; no tuning changes. Every map is harder than the default on autopilot (fewer wins, more extinctions), and none is unwinnable. Narrow vent's wins come earlier: fewer, more crowded lineages cross the valley sooner or not at all. Restless is the hardest (20%). Extinctions still happen at vent-off (median about tick 9,500) on every map, as on the default. Wall time 16–25 min per map on 4 workers.
