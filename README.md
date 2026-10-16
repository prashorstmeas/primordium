# Primordium (working title)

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

## Quickstart (after M0)

```bash
make setup      # Python env via uv
make params     # compile params.json → params.compiled.json
make test       # Python tests + Godot headless tests
make run SEED=1 # headless reference run → runs/
godot -e --path game   # open the editor (WSLg)
```

## Science note

The model is qualitative and dimensionless. It makes real ideas playable: the alkaline-vent and leaky-membrane hypotheses for the origin of chemiosmosis, and Eigen's error threshold. It is not a quantitative simulation. See `docs/SIM_MODEL.md` §16 for references.
