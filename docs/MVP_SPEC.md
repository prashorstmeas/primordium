# MVP Spec — Primordium: Vent to LUCA

Working title: **Primordium**. This document defines *what* the MVP is and how it should feel.
The science model is in `SIM_MODEL.md`; code structure is in `ARCHITECTURE.md`; build order is in `MILESTONES.md`.

## 1. Vision (one paragraph)

The full game spans the Big Bang to galactic expansion, with evolution — variation, inheritance, selection — as the single rule at every scale, and a multiverse you can replay. The MVP proves the core of that idea at one scale: **a population of protocells at an alkaline hydrothermal vent must evolve from leaky, vent-dependent blobs into self-powered cells that survive when the vent dies.** The surviving population's most recent common ancestor is revealed as *your LUCA*.

## 2. MVP scope

**In scope**

- One 2D world: a 64 × 64 vent chamber (ocean at the top, vent at the bottom).
- Run variety (§12): prediction bets on named clades, a "History without you" twin run, and mutator presets.
- Diffusing chemical fields: H₂, CO₂, alkalinity (pH proxy), heat, organics.
- Individual-based protocells with heritable traits and a mutable genome; real mutation, selection and drift.
- Three environmental stages ending with the vent's alkaline output shutting off.
- Four player actions that apply **selection pressure**, never direct genome editing.
- A phylogeny recorded for every division, pruned to living lineages, exportable as Newick.
- Win, two loss endings, and a timeout, each with a short science explainer.
- Deterministic simulation: same seed + same player actions = identical run.
- Save/load by replaying the event log. Windows desktop build.

**Out of scope for the MVP** (park in `docs/IDEAS.md` if they come up)

- Big Bang, star or planet generation; multicellularity; ageing trade-offs; ranks beyond named clades.
- Snapshot rewind / multiverse branching (stretch milestone M7 only).
- GPU compute, 3D, audio beyond placeholder, localisation, mobile, Steam integration.

## 3. Player fantasy and role

The player is **the environment's hand, not a sculptor**. They cannot edit a cell. They decide where pressure falls: who is sheltered, who is moved, where heat stress hits, which lineages get a name. Evolution does the rest. The fun is in reading the population, anticipating the vent's collapse, and nudging the right lineage across the fitness valley in time.

## 4. Core loop

```
Observe (overlays, stats, tree) → Act (shelter / relocate / stress / name)
        ↑                                                ↓
   Learn why (endings, tooltips)  ←  Evolution responds over generations
```

A session lasts roughly 15–30 minutes at mixed speeds.

## 5. Stages

| Stage | Ticks (default params) | What happens | Design intent |
|---|---|---|---|
| 1 Warm vent | 0 – 3,000 | Vent output steady. | Learn the world; leaky cells harvesting the natural gradient dominate near the vent–ocean interface. |
| 2 Flicker | 3,000 – 8,000 | Vent alkalinity and heat alternate high/low every 200 ticks. | Variability rewards generalists and spreads lineages; pumps start paying off. |
| 3 Waning | 8,000 – 9,500, then off | Vent alkalinity and heat fall linearly to zero; a weak H₂ seep remains. | The natural proton gradient disappears. Only lineages with tight membranes and their own pumps survive. |

A banner announces each stage. A vent-strength gauge is always visible.

## 6. Player actions

All actions become **events** in the event log (see `ARCHITECTURE.md` §6), are validated by the simulation (cooldowns included), and replay identically.

| Action | Input | Effect | Cooldown |
|---|---|---|---|
| **Shelter** | Brush-select cells → Shelter | Selected cells: mortality × 0.1, costs × 0.5, for 300 ticks. | 500 ticks |
| **Relocate** | Select ≤ 50 cells → click target | Moves them around the target site (a founder event). | 800 ticks |
| **Heat stress** | Click a site | Raises heat in a radius-6 disc for 200 ticks: selection against heat-intolerant cells there. | 600 ticks |
| **Name clade** | Select cells → Name | Names their most recent common ancestor; colours its descendants; protects it from pruning. Max 8. | none |

Non-event controls: pause, speed (1×, 4×, 16×, Max), brush size, inspect cell, overlay toggle, export.

## 7. Win, loss, timeout

- **Win — LUCA.** Only checked once vent alkalinity is fully off. The population must hold, at every check, for 100 consecutive generations (measured by median generation):
  - ≥ 200 living cells
  - median membrane permeability `p` ≤ 0.2
  - median pump investment `q` ≥ 0.6
  - median genome length `L` ≥ 16
  - mean functional-locus fraction ≥ 0.9

  On win, the game computes the MRCA of all living cells and presents it as **your LUCA**, with its birth tick, generation and traits.
- **Loss — Extinction.** Population reaches 0.
- **Loss — Error catastrophe.** Mean functional-locus fraction < 0.6 for 20 consecutive checks.
- **Timeout.** 60,000 ticks without another ending: "The vent world persists, but life never left it."

Exact thresholds live in params (`SIM_MODEL.md` §15).

## 8. Ending cards (content brief)

Each card has a title, two or three short paragraphs, the run's key graph (population plus mean `p` and `q` over time), and "Play again (new seed)" and "Replay this seed" buttons. Write plain-language text from these points.

- **LUCA.** Every living thing today shares an ancestor that used chemiosmosis, pumping ions across a membrane to make energy. One hypothesis (Lane, Martin, Sojo and colleagues) is that early cells at alkaline vents were leaky and fed on a natural proton gradient. Leaving the vent required tighter membranes and their own pumps. Recent estimates place LUCA around 4.2 billion years ago (Moody et al., 2024). Then show the player's LUCA node.
- **Extinction.** Most lineages that ever lived went extinct. Dependence on one energy source is a trap when the environment changes.
- **Error catastrophe.** Eigen's error threshold: the longest genome a lineage can maintain shrinks as the per-site copying error rate grows. Fidelity costs energy but makes complexity possible.
- **Timeout.** Neutral. Suggest trying shelter or relocation earlier. Add one line on the cost of protection: shelter saves lineages, but over-protected lineages stop purging broken genes (selection that can't see genome quality can't improve it).

Every ending card also shows the **prediction score** (§12.1) and the **"History without you"** comparison (§12.2). Its facts line ends with the run's final `state_hash`, so any build (Windows, Web) can be checked against the Python reference for the same seed and events.

## 9. Screen layout (1280 × 720 base, stretch mode `canvas_items`)

```
┌──────────────────────────────┬──────────────────────────┐
│                              │ Stage banner + vent gauge│
│        WORLD VIEW            │ Stats: pop, gen, traits  │
│   64×64 sites, 9 px each     │ LUCA checklist (5 rows)  │
│   field overlay + cells      │ Action buttons + cooldown│
│                              │ Mini time-series plot    │
├──────────────────────────────┴──────────────────────────┤
│ Clade panel: named clades as rows (colour, name, count, │
│ mean p/q), plus the auto-computed MRCA of survivors      │
└─────────────────────────────────────────────────────────┘
```

- **Overlay toggle:** alkalinity (shown as pH, 6–10), H₂, CO₂, heat, organics, or none.
- **Cells:** small dots. The visual offset within a site comes from a hash of `cell_id`, purely cosmetic. Colour by named clade, otherwise by a `p`→`q` gradient (leaky = amber, pumper = cyan).
- **Inspect (I + click):** shows traits, energy, mass, generation, L and functional fraction.
- **Onboarding:** three dismissible cards in stage 1 covering what you are looking at, what you can do, and what is coming.

## 10. Controls

| Key | Action |
|---|---|
| Space | Pause / resume |
| 1 / 2 / 3 / 4 | Speed 1× (10 ticks/s), 4×, 16×, Max |
| B | Brush select (mouse wheel changes radius) |
| I | Inspect mode |
| S / R / H / N | Shelter / Relocate / Heat stress / Name clade |
| O | Cycle overlay |
| E | Export run (Newick, CSV, event log) |
| F5 / F9 | Save / Load (event-log replay) |
| K | Multiverse: rewind to a snapshot, switch branches (M7) |

## 11. MVP success criteria (playtest)

1. A new player understands the goal within the first 3 minutes (onboarding plus banner).
2. Without player actions, roughly 10–35% of seeds still reach LUCA. Actions should matter, not be mandatory.
3. Skilled play (shelter pumpers before stage 3, relocate founders) noticeably raises the win rate.
4. The run is fully reproducible: replaying a saved event log gives the identical ending and final state hash.
5. Exported `tree.nwk` opens in R (`ape::read.tree`) and the player's named clades are visible as internal labels.

## 12. Run variety (added 17/10/2026)

Mechanics that give each run a goal beyond survival, a payoff at the end, and replay variety. None changes the simulation model: they are scoring, presentation and parameter presets, so parity is unaffected.

### 12.1 Name as a prediction bet

"Name clade" (§6) also places a **bet** that the named lineage will take over.

- When a NAME_CLADE event is accepted, record the bet: the named node, the tick, and the clade's **share at naming** = living cells descended from the named node ÷ living cells.
- At the ending (any except Extinction), a bet **pays** if the named clade's descendants make up ≥ 50% of living cells. Payout = `round(100 × (1 − share at naming))`: picking a small lineage that later dominates scores most; naming the whole population scores nothing.
- Renaming a node replaces its bet. Max 8 bets (the existing `max_named_clades`).
- The ending card lists each bet (name, tick, share at naming, final share, payout) and the total.
- Bets are derived from the sim state at the event tick, so they reproduce exactly on replay. They live outside the core (no state-hash change).

### 12.2 "History without you"

Each run also simulates a **twin**: the same seed and params with an empty event log.

- The twin runs as a separate `Sim` instance on a background worker, started with the main run, never ahead of the main run's tick, and stopped at the main run's end tick (ARCHITECTURE §3 rule 2 allows this; each `Sim` remains single-threaded). Without threads (the Web build) it is stepped on the main thread in the time left in each frame (ARCHITECTURE §10), with the same result.
- The ending card shows both outcomes side by side ("With you: LUCA at tick 21,400 · Without you: extinct at tick 9,350"), plus the two population curves on the run graph.
- If the player issued no accepted events, the card says so instead ("You let evolution run alone").
- If the twin hasn't caught up when the run ends, the card shows a progress bar and fills in when it finishes.

### 12.3 Mutators

Optional modifiers chosen on the new-run screen, stacked like difficulty levels. Each is a **params override preset** in `game/data/mutators.json` (keys that don't affect the warm-up, applied with `with_values`), or a UI rule.

| Mutator | Effect |
|---|---|
| Fast collapse | `wane_ticks` 800 (default 1,500) |
| Sloppy copiers | `mu_max` 0.02 with `trait_mut_scale` 15 (defaults 0.01, 30), so trait drift (`mu × trait_mut_scale` = 0.3) is unchanged |
| Crowded vent | `k_per_site` 2 (default 3) |
| Lean times | `beta_locus` 0.17 (default 0.2) |
| No shelter | Shelter action disabled (UI rule) |

- Active mutators are stored in the save header (ARCHITECTURE §6) so a replay applies the same overrides.
- The ending card lists the active mutators. Exact values are tuning choices: before release, each preset gets a short Python sweep (M3 harness) to confirm the win rate stays above 0 and below the default.


### 12.4 Daily seed and run score (M10)

UI-side only: computed from a finished run's `summary.json`, never fed back into the sim. Implemented twice, `game/ui/score.gd` and `sim/src/primordium_sim/score.py`; both pass the hand-checked cases in `game/tests/fixtures/score_cases.json`.

**Daily seed.** Seed = the first 4 bytes of `sha256("primordium-daily-YYYY-MM-DD")` (the UTC date) as a big-endian integer, `mod 999999 + 1`. "Today's seed" on the new-run screen, `--daily` at launch, or `primordium daily [--date]` in Python. A daily run records `"daily": "YYYY-MM-DD"` in its save header and `summary.json`. Check values: 2026-10-19 → 288402, 2026-12-31 → 550634, 2027-01-01 → 336609, 2028-02-29 → 167741, 2030-07-04 → 64749.

**Score.** Integer arithmetic only (`//` floors; every operand is ≥ 0, so GDScript's truncating `/` agrees). `actions` = accepted events other than NAME_CLADE. `after` = `max(0, end_tick − vent_off_tick)`, where `vent_off_tick` = `stage2_end + wane_ticks` of the run's params (mutators included).

| Part | Value |
|---|---|
| Outcome | WIN 1000, TIMEOUT 300, ERROR_CATASTROPHE 100, EXTINCTION 0 |
| LUCA speed (WIN only) | `max(0, 500 − 500·after // 40000)` |
| Minimal hand (not EXTINCTION) | `max(0, 300 − 60·actions)` |
| LUCA quality (WIN only) | `200·n_func // L` of the LUCA node |
| Bets | `bet_total` (§12.1; 0 when absent) |

**Achievements**, kept per machine in `user://achievements.json` (id → first date):

| Id | Earned when |
|---|---|
| `hands_off` | WIN with ≤ 3 actions |
| `no_shelter` | WIN without an accepted SHELTER |
| `rescue` | a bet paid ≥ 95 points (named at ≤ about 5% share) |
| `fast_luca` | WIN with `after` ≤ 10000 |
| `daily` | the run was a daily seed |

The weights and thresholds come from the 50-seed autopilot sweep in `TUNING_LOG.md` (M10).

### 12.5 Vent maps (M11)

A **vent map** is a different world for the same model: where the vent sits, where the minerals are, and how the vent flickers in stage 2. Picked on the new-run screen ("Vent map"), with `--map=<id>` at launch, or `primordium run|sweep --map <id>` in Python. Maps and mutators combine. Maps live in `game/data/maps.json`; each non-default map has its own compiled params with its own warm-up (ARCHITECTURE §5).

| Map | Overrides | What changes |
|---|---|---|
| Default vent | none | the M3 world |
| Narrow vent | `vent_x0` 28, `vent_x1` 36 (default 24, 40) | half the vent width: less food, more crowding at the source |
| Mineral-rich | `world_seed` 20261021, `mineral_density` 0.1 (default 20261006, 0.05) | twice the catalytic sites, in a different layout |
| Restless | `flicker_period` 200, `flicker_amp` 0.6 (default 400, 0.4) | stage 2 flickers twice as often, down to 40% |

- The save header and `summary.json` record `"map"` (missing means `default`). Load uses that map's params.
- The ending card names the map.
- The **seed of the day** (§12.4) is always on the default map, so every player's daily run is on the same world.
- Each map's values are tuned so a 50-seed autopilot sweep meets the M3 core targets (extinction before stage 3 < 10%, win rate 10–35%); see `TUNING_LOG.md` (M11).

## 13. Rewind and the multiverse (M7, stretch)

- **Snapshots.** Every 1,000 ticks the game captures the full state (fields, cells, RNG, phylogeny, counters, cooldowns, stress zones, stats history, event log), zstd-compressed (~170 KB on the full world). At most 30 per branch are kept; over the cap, every second snapshot in the older half is dropped, so early rewinds stay possible.
- **Rewind** (K, or "Rewind…" on the ending card) picks a snapshot of the current branch and starts a **new branch** there: the event log and bets fork at that tick, and the new branch inherits the earlier snapshots. The original branch is kept unchanged.
- **Multiverse panel.** Branches as a tree: branch tick, outcome and, for a LUCA, its traits. "Switch to selected branch" returns to any branch, including its ending card, so endings can be compared side by side.
- Each branch runs its own "History without you" twin (§12.2). Snapshots are in memory only; saves (F5) store the current branch's event log.

## 14. The opening (M12)

A skippable, ~50 s 3D cinematic before the first run (`game/ui/cosmos.gd`, shaders in `game/ui/cosmos/`). It tells the player where they are, from the largest scale down to the vent. Captions, in order:

1. **Universe** (11 s): "13.8 billion years ago, the universe began. Gravity has since gathered matter into a web of filaments around vast, empty voids." A point cloud of clusters joined by faint filaments.
2. **Galaxy** (13 s): "One galaxy among billions, with about 100 billion stars. Far out on a spiral arm, some 26,000 light-years from the centre, an ordinary star forms." A two- or four-armed logarithmic spiral (22–28° pitch) of young blue stars over an older, warmer disc and bulge.
3. **Solar system** (13 s): "Around it, planets. Only in a narrow band of distances, the habitable or "Goldilocks" zone, is it neither too hot nor too cold for liquid water." Six planets on Keplerian orbits; the habitable zone as a green ring. The camera follows the ocean world inside it, and the guides fade.
4. **The planet, about 4.2 billion years ago** (14 s): "About 4.2 billion years ago: a young ocean world. On its sea floor, warm alkaline water seeps from hydrothermal vents. LUCA, the last common ancestor of all life, may have begun in places like this." Mostly ocean with a few dark volcanic islands, clouds, an atmosphere rim, a close young Moon, and a dimmer, redder young Sun. The camera descends to the sea and fades underwater.

Sources: universe age (Planck 2018); Sun's distance from the galactic centre (~26,000 light-years); LUCA age (Moody et al. 2024, as in §8); the alkaline-vent hypothesis (§8).

- **When it plays:** automatically on first launch only (`intro_seen` in `user://settings.json`), from "Watch the opening" on the new-run screen, and before each run if "Play the opening before each run" is ticked (off by default). Any key, a click or the Skip button ends it.
- **Never:** headless, with `--no-intro`, or with `--quit-on-end` or `--autostart`.
- **Per seed:** the opening is seeded from the run seed (arms, planet layout, sea level), so each seed gets its own look of world. It is UI only and never touches the sim (ARCHITECTURE §10).
