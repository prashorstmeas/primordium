# M5 playtest checklist (Eric)

WSL has no display, so the game was only checked headless (`make test`, including `test_ui_smoke.gd`). These checks need a real window.

## Running the game

Easiest (since M6): `make export-win`, then run `build/windows/Primordium.exe`, either from WSL (`./build/windows/Primordium.exe -- --seed=31`) or by opening `\\wsl.localhost\Ubuntu\home\measp\projects\primordium\build\windows` in Explorer. WSLg also works: `godot --path game` opens a window from WSL.

Alternatively, open the project in Godot 4.7.2 (*Import* → `game/project.godot`) and press F5.

Playtest launch options (Godot command line, after `--`):

```
godot.exe --path <game folder> -- --seed=31 --autostart [--mutators=fast_collapse,lean_times] [--set=key=value ...]
```

`--set` overrides are recorded in the save header and in `summary.json` as `dev_overrides`. `--speed=1..4` sets the starting speed; `--quit-on-end` exports the run and quits at the ending. F5 saves, F9 loads.

## Reaching each ending (seeds from M3 run 11, autopilot)

| Ending | Launch options | Expected (no actions) |
|---|---|---|
| LUCA | `--seed=31 --autostart` | WIN at tick 13,700 |
| Extinction | `--seed=12 --autostart` | extinct at tick 9,481 |
| Error catastrophe | `--seed=5 --autostart --set=init_r=0 --set=L_init=40` | at tick 2,150 |
| Timeout | `--seed=24 --autostart --set=max_ticks=15000` | TIMEOUT at 15,000 |

Use speed 4 (Max) to get there quickly.

## Checklist

- [ ] New-run screen: seed box, five mutators, Start.
- [ ] Onboarding: three cards in stage 1; they disappear at stage 2.
- [ ] Overlays (O): pH, H₂, CO₂, heat, organics, none. The vent is at the bottom, the ocean at the top, and pH fades as the vent wanes.
- [ ] Cells: amber (leaky) near the interface early; cyan (pumpers) take over after the collapse; named clades get their own colour.
- [ ] Speeds 1×, 4×, 16×, Max and pause (Space). The UI stays responsive at Max.
- [ ] Brush (B): drag selects (white), right-click deselects, the wheel changes size.
- [ ] Shelter (S), Relocate (R + click), Heat stress (H + click), Name clade (N + dialog) all work; cooldown bars fill back up; using an action during its cooldown shows "rejected: cooldown".
- [ ] Inspect (I + click) shows a cell's traits.
- [ ] The LUCA checklist ticks up after the vent is off, and a streak counter appears.
- [ ] Each ending above shows its card, explainer text, run graph, bets and "History without you" (with a progress line until the twin finishes).
- [ ] With at least two mutators on, the card lists them; with No shelter, the Shelter button is disabled.
- [ ] F5 saves; F9 lists saves and loads one behind a progress bar (toast says the hash was verified).
- [ ] **M7:** play to an ending, press K, rewind to a snapshot, play that branch to its ending, rewind again (from the branch), finish, and compare the three endings in the multiverse panel; "Switch to selected branch" brings back each ending card.
- [ ] Export (E) and "Open folder" create `timeseries.csv`, `tree.nwk`, `summary.json`, `events.json`; named clades show as internal labels when `tree.nwk` is opened in R with `ape::read.tree`.
