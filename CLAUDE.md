# CLAUDE.md — Primordium

## Start here
1. Open `docs/MILESTONES.md` and work on the **first unchecked milestone only**.
2. Read only the docs that milestone lists under *Read*. Don't read the whole `docs/` folder up front.

## Commands
`make setup` · `make params` · `make test` (= `test-py` + `test-godot`) · `make golden` · `make parity` · `make run SEED=1` · `make sweep` · `make bench` · `make lint`
Godot binary: `$GODOT` (default `godot`). It must report 4.7.x.

## Hard rules
- `sim/` (Python) is the reference. Change the model there first, then `make golden`, then port to `game/sim/`, then `make parity`. Update `docs/SIM_MODEL.md` in the same change.
- Edit parameters only in `game/data/params.json` (and a vent map's overrides only in `game/data/maps.json`), then run `make params`. Never hand-edit `params.compiled.json`, `params.<map>.compiled.json` or anything in `game/tests/golden/`. After changing `maps.json`, also run `make golden` (the map goldens record each map's compiled params).
- Core code (`sim/src/primordium_sim/`, `game/sim/`) follows the determinism contract in `docs/ARCHITECTURE.md` §3. No exceptions without updating that section.
- RNG draw order is spec (`docs/SIM_MODEL.md` §7). Adding, removing or reordering a draw means updating the spec, both implementations and the goldens together.
- In M3, tune by editing `params.json` only. Changing model equations needs Eric's approval.
- Don't upgrade Godot, switch the renderer, or add dependencies without asking.
- A milestone is done only when its acceptance checks pass. Then tick it in `docs/MILESTONES.md` with the date and a one-line result.

## Corrections log
Add a dated rule here only after a real mistake, phrased as what to do instead.
- 2026-10-06: In GDScript, a method that shadows a global (e.g. `rng.gd` `seed`) must be called as `self.name()` inside its class, or the global runs instead. Only silence `shadowed_global_identifier` when the spec requires the name. Make tests check that state actually changed, not just that two runs agree.
