# MVP Spec — Primordium: Vent to LUCA

Working title: **Primordium**. This document defines *what* the MVP is and how it should feel.
The science model is in `SIM_MODEL.md`; code structure is in `ARCHITECTURE.md`; build order is in `MILESTONES.md`.

## 1. Vision (one paragraph)

The full game spans the Big Bang to galactic expansion, with evolution — variation, inheritance, selection — as the single rule at every scale, and a multiverse you can replay. The MVP proves the core of that idea at one scale: **a population of protocells at an alkaline hydrothermal vent must evolve from leaky, vent-dependent blobs into self-powered cells that survive when the vent dies.** The surviving population's most recent common ancestor is revealed as *your LUCA*.

## 2. MVP scope

**In scope**

- One 2D world: a 64 × 64 vent chamber (ocean at the top, vent at the bottom).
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
- **Loss — Error catastrophe.** Mean functional-locus fraction < 0.5 for 20 consecutive checks.
- **Timeout.** 60,000 ticks without another ending: "The vent world persists, but life never left it."

Exact thresholds live in params (`SIM_MODEL.md` §15).

## 8. Ending cards (content brief)

Each card has a title, two or three short paragraphs, the run's key graph (population plus mean `p` and `q` over time), and "Play again (new seed)" and "Replay this seed" buttons. Write plain-language text from these points.

- **LUCA.** Every living thing today shares an ancestor that used chemiosmosis, pumping ions across a membrane to make energy. One hypothesis (Lane, Martin, Sojo and colleagues) is that early cells at alkaline vents were leaky and fed on a natural proton gradient. Leaving the vent required tighter membranes and their own pumps. Recent estimates place LUCA around 4.2 billion years ago (Moody et al., 2024). Then show the player's LUCA node.
- **Extinction.** Most lineages that ever lived went extinct. Dependence on one energy source is a trap when the environment changes.
- **Error catastrophe.** Eigen's error threshold: the longest genome a lineage can maintain shrinks as the per-site copying error rate grows. Fidelity costs energy but makes complexity possible.
- **Timeout.** Neutral. Suggest trying shelter or relocation earlier. Add one line on the cost of protection: shelter saves lineages, but over-protected lineages stop purging broken genes (selection that can't see genome quality can't improve it).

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

## 11. MVP success criteria (playtest)

1. A new player understands the goal within the first 3 minutes (onboarding plus banner).
2. Without player actions, roughly 10–35% of seeds still reach LUCA. Actions should matter, not be mandatory.
3. Skilled play (shelter pumpers before stage 3, relocate founders) noticeably raises the win rate.
4. The run is fully reproducible: replaying a saved event log gives the identical ending and final state hash.
5. Exported `tree.nwk` opens in R (`ape::read.tree`) and the player's named clades are visible as internal labels.
