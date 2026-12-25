# Primordium (working title)

[![CI](https://github.com/prashorstmeas/primordium/actions/workflows/test.yml/badge.svg)](https://github.com/prashorstmeas/primordium/actions/workflows/test.yml)

By Prashorst (Eric) Meas.

An evolution game where **variation, inheritance and selection** drive everything. The MVP is one scale of the full vision: protocells at an alkaline hydrothermal vent must evolve from leaky, vent-dependent blobs into self-powered cells before the vent dies. The surviving population's common ancestor is revealed as **your LUCA**.

The player applies selection pressure (shelter, relocate, heat stress, name clades) and never edits genomes. The simulation is deterministic: same seed + same actions = same universe. That sets up the later "multiverse" replay mechanic.

## How this repo is built

These docs are written so Claude Code can build the MVP milestone by milestone:

| File | What it's for |
|---|---|
| `CLAUDE.md` | Short operating rules for Claude Code |
| `docs/MILESTONES.md` | Build order M0–M7 with acceptance checks. **Start here.** |
| `docs/MVP_SPEC.md` | Game design: stages, actions, endings, UI |
| `docs/SIM_MODEL.md` | The science model: equations, tick order, RNG draw order, parameters |
| `docs/ARCHITECTURE.md` | Repo layout, determinism contract, bit-exact formats, parity tests |
| `docs/REQUIREMENTS.md` | Hardware, OS, software versions, install checklist |

Kick-off prompt for Claude Code, run from the repo root:

> Read CLAUDE.md, then complete the first unchecked milestone in docs/MILESTONES.md. Stop when its acceptance checks pass and summarise what you did.

## Stack

Godot 4.7 (GDScript, Compatibility renderer) for the game. Python 3.12 for the reference model and tuning. Windows 11 + WSL2 Ubuntu 24.04 for development. Details in `docs/REQUIREMENTS.md`.

## Quickstart

```bash
make setup      # Python env via uv
make params     # compile params.json (and mutators.json) → *.compiled.json
make test       # Python tests + Godot headless tests (parity, replay, run variety, UI smoke)
make parity     # Godot vs Python reference, bit for bit
make bench      # Godot ticks/s on the full world
make run SEED=1 # headless reference run → runs/
```

## Playing

Open `game/project.godot` in Godot 4.7.2 and press F5 (on Windows, see `docs/PLAYTEST_M5.md`). Pick a seed and optional mutators, then steer evolution through the vent's collapse:

- **B** brush-select cells (wheel = size), **S** shelter, **R** relocate (then click a target), **H** heat stress (click a site), **N** name a clade (your bet that it takes over), **I** inspect, **O** cycle overlays.
- **Space** pause, **1–4** speed (1×, 4×, 16×, Max), **E** export the run (`timeseries.csv`, `tree.nwk`, `summary.json`, `events.json`).

Every ending card scores your bets and shows **"History without you"**: the same seed replayed with no actions, so you see what your choices changed. **F5/F9** save and load; **K** opens the multiverse: rewind to any snapshot (every 1,000 ticks) to start a new branch, then compare the endings.

## Methods and the units they demonstrate (Monash Master of Health Data Analytics)

| Method in this project | Unit |
|---|---|
| Deterministic individual-based simulation; bit-exact Python reference and GDScript port | FIT9136 Python |
| Monte Carlo sweeps over seeds; targets judged with binomial standard errors (e.g. ±7 pp at 50 seeds) | EPM5003 Statistical Inference |
| "History without you": a counterfactual twin run under the same seed, contrasting outcomes with and without the player's interventions | EPM5018 Causal Inference |
| Phylogeny reconstruction, pruning, MRCA and Newick export (readable by `ape::read.tree`) | BMS5021 Bioinformatics |
| Tuning notebook: wrangling per-run trajectories and summaries with pandas, error-threshold plot | FIT5196 Data Wrangling, ETC5510 Data Analysis |
| Reproducible pipeline: locked `uv` environment, golden files, parity tests, milestone PRs | ETC5513 Collaborative and Reproducible Practices |

## Science note

The model is qualitative and dimensionless. It makes real ideas playable: the alkaline-vent and leaky-membrane hypotheses for the origin of chemiosmosis, and Eigen's error threshold. It is not a quantitative simulation. See `docs/SIM_MODEL.md` §16 for references.
