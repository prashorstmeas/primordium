# TASKS — Primordium MVP build

Working list for the M0–M6 build. Milestone ticks live in `docs/MILESTONES.md`.

## M0 — Scaffold
- [x] Repo layout, .gitignore, Makefile (Godot 4.7 check)
- [x] sim/pyproject.toml + empty modules that import
- [x] Godot project (gl_compatibility, 1280×720, canvas_items, ui/main.tscn)
- [x] params.json with every §15 key; build_params.py (schema, compiled format, stub warm-up)
- [x] run_tests.gd runner
- [x] Accept: `make setup && make params && make test` on a clean clone

## M1 — Bit-exact primitives
- [x] rng.py / rng.gd: seed, next_u32, uniform, randint, irwin_hall, get/set_state
- [x] Float hex/base64 helpers (state.py / state.gd)
- [x] make_golden.py → golden/rng.json + golden/floats.json; test_rng.gd exact compare
- [x] Python statistical tests (uniform mean, Irwin–Hall moments, randint range)
- [x] Fix: rng.gd `_init` called global `seed()` instead of the method (state stayed all-zero)
- [x] Accept: `make parity` 4 seeds × 1,000 exact; 1,000 doubles (neg, subnormal, ±0) round-trip
## M2 — Python reference simulation
- [x] world.py: schedule, boundaries, diffusion, reactions, real warm-up
- [x] cells.py, metabolism.py, mutation.py (draw order §7)
- [x] phylogeny.py: nodes, prune, MRCA, Newick
- [x] events.py: four events, validation, cooldowns, relocation offsets
- [x] stats.py: check rows, endings
- [x] state.py: state_bytes, state_hash, dump_state
- [x] sim.py: Sim.new / step / queue_event / outputs
- [x] cli.py: run, sweep
- [x] Tests: conservation, boundaries, determinism, mutation rate, draw order, phylogeny, events, offsets
- [x] SIM_MODEL.md: record every ambiguity resolved in code
- [x] Accept: make test-py (45 pass); 20,000 ticks in 91 s; full 60,000-tick make run ~200 s; Newick parses
## M3 — Tuning (Python only)
- [x] Tuning harness `primordium_sim.tuning` (4 suites, 6 targets, resumable)
- [x] Notebook `sim/notebooks/01_tuning.ipynb` (reads harness output)
- [x] docs/TUNING_LOG.md started; baseline (50 seeds) logged
- [x] Target 5 unreachable at defaults (viability floor = err_cat_frac); fixed via functional_min_frac 0.3
- [x] Genome quality: func_frac ≥ 0.9 and L ≥ 16 reachable (wins from scan 5 on)
- [x] Stage-3 bottleneck: ALK decay 0.004 + c_locus 0.002 give 19–38% autopilot wins (scan 7–8)
- [x] Scan 8 (shelter strength) resume + log
- [x] Tie-break: youngest approved 17/10/2026, harness default
- [x] Scan 9: youngest tie-break shelter variants (R3 candidate, +44 pp on 16 seeds)
- [x] Candidate R3 written to params.json; make params; test_events cooldown test keeps vent on
- [x] MVP_SPEC (shelter ×0.1/×0.5, wane 8,000–9,500, Timeout line) and SIM_MODEL §15 updated
- [x] docs/IDEAS.md: Levin ideas parked
- [x] Acceptance run 10: 5/6 pass; target 5 failed (control evolves r, func_frac floor ~0.51)
- [x] err_cat_frac 0.6 from exact threshold replay (control 100%, autopilot unchanged)
- [x] Acceptance run 11 with final params: 6/6 pass
- [x] Notebook executed against final run with nbclient (dev dep added 17/10/2026); outputs saved
- [x] Tick M3, open PR m3-tuning → main
## M4 — Godot port + parity + bench
- [x] make_golden.py `run`: params_small + run_{1,2,3}.json, scripted events (all 4 types, accepted + rejected)
- [x] Port params, cells, world, metabolism, mutation, phylogeny, events, stats, state, sim to game/sim/
- [x] test_parity.gd: 3 seeds × 41 hashes, event results, outcome, luca_node, Newick
- [x] Sabotage check: one reassociated sum fails parity at tick 10; diff_state names the cell and column
- [x] tools/diff_state.py (+ 2 Python tests)
- [x] bench.gd: ~2,000 cells with turnover, 48.5 ticks/s
- [x] Extra: full-world seed 31 WIN at 13,700 matches Python (13 hashes, outcome, LUCA node)
## M5 — Playable game
- [x] Mutators: game/data/mutators.json → mutators.compiled.json (hex floats, warm-up keys rejected); Python loader + tuning --mutators
- [x] ui/session.gd: issued-event log, bets, twin thread, export (4 files), save/replay, dev --set overrides
- [x] ui/: world_view (overlay texture + MultiMesh), hud, plot, clade_panel, main (frame loop, controls, new-run, onboarding, ending card)
- [x] test_replay.gd, test_variety.gd, test_ui_smoke.gd (headless; drives the real scene)
- [x] run_tests.gd runs tests on the first frame (nothing is in the tree during _initialize)
- [x] docs/PLAYTEST_M5.md: Windows launch, seeds/overrides per ending, manual checklist
- [x] Mutator sweeps: all five pass (sloppy 14%, lean 16% on 50 seeds; fast, crowded 12.5% on 16)
- [x] 50-seed confirmation: fast_collapse 24%, crowded_vent 16% (default 34%)
- [x] Eric's manual playtest (docs/PLAYTEST_M5.md), passed 18/10/2026
## M6 — Save/load + Windows build
- [x] ui/saves.gd: save (.json + .hash sidecar), list, read; incremental replay (begin_replay/advance_replay)
- [x] Pending events at the save tick survive load; params mismatch refused
- [x] F5 save, F9 list + load behind a progress bar with hash verification
- [x] test_save_load.gd (3 random ticks) + UI F5/F9 test; two-process save → quit → load check (tick 3,081, hash match)
- [x] export_presets.cfg (Windows x86_64, data/*.json included, tests excluded); templates 4.7.2 installed (SHA-512 verified)
- [x] make export-win → build/windows/Primordium.exe (109 MB); ran on Windows 11 via interop: seed 31 WIN at 13,700, final hash = Python
- [x] Launch options --speed, --quit-on-end
- [x] WSLg screenshots: fixed onboarding text, opaque panels, card over the ocean, name dialog bet preview
- [ ] Web preset: skipped (single-threaded web build has no Thread; the twin needs one)

## M7 — Rewind and the multiverse (stretch)
- [x] game/sim/snapshot.gd: full state incl. phylogeny, stats, event log, scheduled; var_to_bytes + zstd
- [x] Session: snapshot every 1,000 ticks, cap 30 with thinning; branch(i) forks log, bets, snapshots; own twin
- [x] test_multiverse.gd: round trip hash-equal at every tick (restores at 100 and 250), divergence, cap, compression
- [x] Sabotage: skipping the RNG restore fails at tick 101
- [x] Multiverse panel (K, ending card "Rewind…"): branch tree with outcomes/LUCA traits, rewind, switch
- [x] UI test: rewind twice in one session, three endings listed, switch back to the original ending
- [x] Full world: ~170 KB per snapshot, capture ~3 ms, restore ~5 ms
- [x] Eric: rewind twice in one session and compare endings, passed 18/10/2026

## Found along the way
- Godot 4.7.2: elements of a `const X: Array[PackedStringArray]` read back as empty strings (printing the array shows them). Use an untyped const.
- WSLg works here (DISPLAY=:0): the game can run windowed from WSL and be screenshotted. Earlier "no display" assumption was wrong.
- /mnt/c showed a stale view of %APPDATA%\Godot right after the exe wrote there; PowerShell saw the files.
- Exported .exe needs chmod +x for WSL interop (make export-win does it).
- Godot: during SceneTree._initialize nothing is inside the tree (not even root); scene tests must run from the first frame.
- UI components build their children in _init, so main.gd can use them before their _ready runs.
- Sloppy copiers as first specified (mu_max 0.015) made the game easier (50% vs 19%): trait mutation scales with mu, so it sped up the valley crossing.
- Headless test exit prints 1 texture + default theme leak (engine shutdown of a custom SceneTree); not a game leak.
- Godot 4.7.2 packed arrays alias by reference (local copy, nested Array element, function arg); the port relies on it for in-place field and cell updates.
- GDScript `int` has no `bit_count()`; cells.gd has a popcount helper.
- Godot's JSON parses every number as float; event payloads accept integral floats (same rule as Python's _int).
- Newick name sanitising: Python `\s` is Unicode whitespace, Godot RegEx `\s` is ASCII only. Names with non-ASCII whitespace would differ; goldens use ASCII.
- Godot full-world run is ~1.7× slower than Python at ~300–400 cells (108 s vs 62 s for 13,700 ticks); fine for play.
- M3 win rate 34% is 1 pp under the 35% ceiling; first lever if it drifts up is shelter strength, not core params.
- Error-threshold control escapes by evolving r when fidelity is cheap; err_cat_frac 0.6 catches it (exact replay, ending-only param).
- GitHub repo prashorstmeas/primordium (private) created 17/10/2026; one branch + PR per milestone.
- Scan 8: continuous shelter prevents every stage-3 extinction, but rescued and even autopilot-winning seeds then TIMEOUT. q clamps at 1.0, so the policy's cell_id tie-break re-shelters the same oldest cells forever.
- WSL restarted twice during long sweeps (07/10/2026), killing detached runs. Harness now resumes from partial.jsonl.
- Python 3.12's `sum()` is Neumaier-compensated; state-affecting sums must be explicit loops (ARCHITECTURE §3 rule 8).
- Godot 4.7.2 `minf`/`maxf` return −0.0 on ±0 ties in either order; core code writes min/max as comparisons (§3 rule 4).
- Default params, seed 1: func_frac drifts to ~0.56 by tick 4,000, close to err_cat_frac 0.5 (M3 tuning input).
- R isn't installed in WSL; Newick validity is checked by a Python parser test instead of ape::read.tree.
- Godot 4.7.2 parses the literal `2.2250738585072014e-308` as `0.0`. Real evidence for ARCHITECTURE §3 rule 5 (no decimal literals in core).
- Godot's `+ × ÷ sqrt` match numpy bit-for-bit on 1,000 pairs, including subnormals (floats.json).
- Godot pinned at 4.7.2 (Eric's choice, 06/10/2026); REQUIREMENTS.md updated.
- `make test-godot` runs a headless `--import` first so a clean clone has `.godot/`.
- run_tests.gd uses a Logger (Godot ≥ 4.5) so script errors fail the test instead of passing silently.
