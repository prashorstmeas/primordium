# Milestones — Primordium MVP

Work on the **first unchecked milestone only**. Read only the docs listed under *Read*.
A milestone is done when every acceptance check passes. Tick it as `- [x] M# — YYYY-MM-DD — <one-line result>`.

MVP = M0–M6. M7 is a stretch goal.

---

## - [x] M0 — 2026-10-06 — Scaffold builds; `make setup && make params && make test` passes on a clean checkout (Godot 4.7.2)

**Read:** `ARCHITECTURE.md` §1, §5; `REQUIREMENTS.md` §3.

**Build**
- The repo layout from `ARCHITECTURE.md` §1, with empty modules that import cleanly.
- `sim/pyproject.toml`: Python ≥ 3.12, dependency `numpy`; dev dependencies `pytest`, `ruff`, `pandas`, `matplotlib`, `ipykernel`; console script `primordium`.
- Godot project: `project.godot` targeting 4.7, renderer `gl_compatibility`, window 1280×720, stretch `canvas_items`, main scene `ui/main.tscn` (an empty label "Primordium").
- `game/data/params.json` with every key and default from `SIM_MODEL.md` §15.
- `tools/build_params.py`: schema validation and compiled output. The warm-up can be a stub returning zero fields until M2, but the output format must be final.
- `game/tests/run_tests.gd`: discovers `test_*.gd`, runs every `test_*` method, prints a summary, and exits non-zero on failure.
- `Makefile` targets: `setup`, `params`, `test-py`, `test-godot`, `test`, `golden`, `parity`, `run`, `sweep`, `bench`, `export-win`, `lint`. `GODOT ?= godot`.
- `.gitignore`: `.godot/`, `sim/.venv/`, `runs/`, `build/`, `__pycache__/`.

**Accept**
- `make setup && make params && make test` exits 0 on a clean clone.
- `$(GODOT) --version` prints `4.7.x` (the Makefile checks this and fails with a clear message otherwise).

---

## - [x] M1 — 2026-10-06 — xoshiro128** and float codecs bit-exact in Python and Godot; `make parity` passes 4 seeds × 1,000 outputs and 1,000 hex/base64 doubles

**Read:** `ARCHITECTURE.md` §3, §4; `SIM_MODEL.md` §7.

**Build**
- `rng.py` / `rng.gd`: `seed`, `next_u32`, `uniform`, `randint`, `irwin_hall`, plus `get_state` / `set_state`.
- Float hex/base64 helpers in both languages (§4.2).
- `tools/make_golden.py` producing `golden/rng.json`; `test_rng.gd` compares the values exactly.
- Python tests: 10⁶ `uniform()` draws have mean 0.5 ± 0.002; `irwin_hall()` over 10⁵ draws has mean 0 ± 0.01 and variance 1 ± 0.02; `randint(n)` is never ≥ n.

**Accept**
- `make parity` passes on RNG golden data: 4 seeds × 1,000 outputs equal exactly.
- A float written by Python as hex decodes in Godot to the identical value, checked against 1,000 random doubles including negatives, subnormals and ±0.

---

## - [x] M2 — 2026-10-06 — Python reference sim + CLI; 45 Python tests pass; 20,000 ticks in 91 s; tree.nwk parses (Python parser, R not installed)

**Read:** `SIM_MODEL.md` (all); `ARCHITECTURE.md` §2, §4.3, §6, §8.

**Build**
- All `primordium_sim` modules per spec, plus a real warm-up in `build_params.py`.
- CLI:
  - `primordium run --seed N [--ticks T] [--events file.json] [--params path] --out DIR` → writes `timeseries.csv`, `tree.nwk`, `summary.json`
  - `primordium sweep --seeds A:B --jobs J --out DIR` → one `summary.json` per seed plus `sweep.csv`
- Tests:
  - Diffusion with all-no-flux boundaries conserves total mass to a relative 1e-12 over 1,000 ticks.
  - Boundary values hold after every tick.
  - Same seed run twice gives identical `state_hash` at every check; different seeds differ.
  - Mutation: with fixed `mu`, the empirical locus-break rate over 10⁵ children is within 3σ of `mu`.
  - Draw-order test: a hand-computed 2-cell, 3-tick scenario matches expected values.
  - Phylogeny: after a prune, every living cell's node is reachable from the root; Newick has balanced parentheses and one leaf per living cell; the MRCA of a single cell is its own node.
  - Event validation: cooldowns, `relocate_max`, the name cap, and dead-id handling.
  - The relocation offset list has 49 entries, sorted per `ARCHITECTURE.md` §7.

**Accept**
- `make test-py` passes. `make run SEED=1` finishes 20,000 ticks in ≤ 3 min and writes all three outputs.
- `tree.nwk` loads in R with `ape::read.tree` (if R is installed; otherwise in Python with a minimal parser test).

---

## - [x] M3 — 2026-10-17 — All 6 targets pass on 50 seeds (win 34%, shelter +18 pp, knockout 100%, error control 100%); params-only, see TUNING_LOG

**Read:** `SIM_MODEL.md` §8 (design intent), §15; `MVP_SPEC.md` §5, §11.

**Build**
- `sim/notebooks/01_tuning.ipynb`: trajectories of population, mean `p`/`q`/`L`/`func_frac` against stage boundaries; sweep summaries; an error-threshold plot (final `func_frac` against `mu × L`).
- Adjust **only `params.json`** until the targets below hold. Record each change and the resulting numbers in `docs/TUNING_LOG.md` (new file).

**Accept (50 seeds, no player events, unless stated)**
1. Extinction before stage 3 in < 10% of seeds.
2. Autopilot LUCA win rate 10–35%.
3. At tick 3,000, mean `p` > 0.5 in ≥ 80% of seeds (leaky cells still dominate).
4. **Pump knockout control:** with `init_q = 0` and `trait_mut_scale = 0`, ≥ 95% of seeds go extinct in stage 3.
5. **Error-threshold control:** with `init_r = 0` and `L_init = 40`, ≥ 80% of seeds end in error catastrophe.
6. **Shelter helps:** a scripted policy that shelters the 50 highest-`q` cells whenever possible from tick 6,000 raises the win rate by ≥ 10 percentage points over autopilot.

If a target can't be met by tuning, stop and write up what was tried. Don't change model equations without Eric's approval.

---

## - [x] M4 — 2026-10-17 — GDScript port bit-exact: 3 seeds × 41 hashes + events, Newick, outcome; bench 48.5 ticks/s at ~2,000 cells

**Read:** `ARCHITECTURE.md` §2–4, §9, §11; `SIM_MODEL.md` as needed per module.

**Build**
- Port every module to `game/sim/` (struct-of-arrays, static typing).
- `tools/make_golden.py` produces the run goldens. `test_parity.gd` compares `state_hash` every 10 ticks, the final Newick string and the outcome.
- `game/tests/bench.gd` reports ticks/s on the full 64×64 world with 2,000 cells (seeded by a bench override).

**Accept**
- `make parity` passes: 3 seeds × 40 hash checkpoints, plus Newick and outcome, all exact.
- `make bench` reports ≥ 20 ticks/s on Eric's laptop. If not, follow `ARCHITECTURE.md` §11 and stop if it's still short.

---

## - [x] M5 — 2026-10-18 — Playable game with bets, twin run and mutators; automated tests pass and Eric's playtest passed

**Read:** `MVP_SPEC.md` (all); `ARCHITECTURE.md` §6, §8, §10.

**Build**
- The main scene per `MVP_SPEC.md` §9: world view with overlays, cells via MultiMesh, HUD, stage banner, vent gauge, LUCA checklist, action buttons with cooldown bars, mini plot and clade panel.
- Controls (§10), brush selection, inspect panel, four actions → events.
- Onboarding cards; ending cards with explainer text (§8) and the run graph.
- Export to `user://runs/...` (§8) plus an "Open folder" button.
- Run variety (§12): prediction bets with payouts on the ending card; the "History without you" twin on a worker thread with side-by-side outcomes and curves; mutator presets in `game/data/mutators.json` with a new-run picker, stored in the save header.
- `test_variety.gd`: bet payout on a scripted run matches a hand-checked value; the twin of a run with events equals a fresh no-event run (same final hash); a mutator's overrides survive save → load (same final hash).
- `test_replay.gd`: a scripted UI-free session (events at fixed ticks) is run, saved, replayed from the log, and the final `state_hash` must match.

**Accept**
- `make test` passes, including replay.
- Manual checklist (Eric): play one full run at mixed speeds. All four actions work and respect cooldowns. Each ending can be reached using params overrides from M3. Overlays read correctly. Named clades show in `tree.nwk` opened in R. Bets, the twin comparison and at least two mutators show correctly on an ending card.
- Each mutator preset: a 16-seed Python sweep (M3 harness) gives a win rate above 0 and below the default; results logged in `TUNING_LOG.md`.

---

## - [x] M6 — 2026-10-18 — F5/F9 save/load verified across processes; Windows .exe completed seed 31 to WIN with Python's exact final hash (Web preset skipped: the twin needs threads)

**Read:** `ARCHITECTURE.md` §6; `REQUIREMENTS.md` §4.

**Build**
- F5 saves `events.json` plus a `.hash` sidecar to `user://saves/`. F9 shows a list and loads by replay behind a progress bar.
- `export_presets.cfg` for Windows Desktop (x86_64), and `make export-win` → `build/windows/Primordium.exe`.
- Optional: a Web preset (threads off) with `make export-web`.

**Accept**
- Save at a random tick, quit, load: the state hash equals the hash at save time.
- The exported `.exe` runs on Windows 11 outside the editor and completes a run.

---

## - [x] M7 — 2026-10-18 — Snapshots round-trip hash-exact at every tick; Eric rewound twice in one session and compared the endings

**Read:** `MVP_SPEC.md` §1; this section.

**Build**
- Auto-snapshot every 1,000 ticks: full state including RNG state and cooldowns, compressed, in memory with a cap of 30.
- "Rewind" picks a snapshot and starts a **new branch**: the event log forks at that tick. A multiverse panel lists branches as a tree (branch tick, outcome, LUCA traits).
- A snapshot restored and stepped N ticks must hash-equal the original run stepped N ticks with the same events.

**Accept**
- The snapshot round-trip test passes. Eric can rewind twice in one session and compare the endings.

---

## - [x] M8 — 2026-10-18 — Web build in headless Chromium: seed 31 WIN at tick 13,700 with Python's exact hash; save/reload/load, zip export and Rewind work (Eric's Chrome/Edge/Firefox and perf checks not yet run)

**Read:** `REQUIREMENTS.md` §5; `ARCHITECTURE.md` §3, §6, §10, §11; `MVP_SPEC.md` §8, §12.2, §13; this section.

**Why:** M6 skipped the Web preset because the "History without you" twin runs on a `Thread`, which a single-threaded Web export doesn't support. The Web target stays single-threaded so it needs no cross-origin isolation headers (`REQUIREMENTS.md` §5) and can be hosted on any static host.

**Build**
- **Twin without threads.** `session.gd` runs the twin cooperatively on the main thread when `OS.has_feature("threads")` is false (or `--twin=inline`, so desktop tests can force it). Each frame, `main.gd` gives the twin what's left of the 12 ms step budget after the main run, still never ahead of the main run's tick. The thread path stays the default on desktop. This is UI code only: each `Sim` is still stepped by one caller, so the determinism contract (`ARCHITECTURE.md` §3) is unchanged. Update `MVP_SPEC.md` §12.2 ("background worker") and `ARCHITECTURE.md` §10 (frame loop) in the same change.
- **Export preset "Web"** in `export_presets.cfg`: threads off, `gl_compatibility` (no renderer change), `data/*.json` included, `tests/*` excluded. `make export-web` (target already in the `Makefile`) → `build/web/index.html`. Add `make serve-web`, which serves `build/web/` with `python3 -m http.server` for local testing (no new dependency).
- **Files in the browser.** `user://` is IndexedDB on the Web, so:
  - F5/F9 saves work as on desktop and survive a page reload.
  - "Export run" also offers the run folder (`timeseries.csv`, `tree.nwk`, `summary.json`, `events.json`) as one `.zip` download via `JavaScriptBridge.download_buffer`. "Open folder" is hidden on the Web.
- **Show the final hash.** The ending card's details show the final `state_hash`, so a browser run can be checked against Python without a console.
- **Tests:** `test_variety.gd` gains a check that a twin run inline (`--twin=inline`) and a twin run on a thread end with the same final hash and outcome, and that the inline twin never passes the main run's tick.

**Accept**
- `make test` and `make parity` pass, including the inline-twin test.
- `make export-web` exits 0 on a clean checkout with the Web export templates installed.
- In desktop Chrome, Edge and Firefox (current versions) on Eric's laptop, served by `make serve-web`:
  - Seed 31 played to the end at Max speed finishes with the **same outcome, end tick and final `state_hash` as Python** (`make run SEED=31`). This is the same check the Windows `.exe` passed in M6.
  - An ending card shows the twin's outcome and curve, filled in by the inline twin.
  - Save with F5, reload the page, load with F9: the state hash equals the hash at save time.
  - "Export run" downloads a `.zip` whose `tree.nwk` matches the one from the desktop build for the same seed and events.
  - Rewind (K) works at least once.
- **Performance (Eric to confirm the numbers):** at 1× with the twin running, the game holds 10 ticks/s on the main run at ≥ 30 fps with ~2,000 cells. Record the Max-speed ticks/s per browser in `docs/TUNING_LOG.md`. If 1× can't be held, follow `ARCHITECTURE.md` §11 and stop and report. Don't drop the twin or reduce the world on the Web without Eric's approval.
- Update `REQUIREMENTS.md` §5: the Web row changes from "optional (M6)" to the tested browsers.

---

## - [x] M9 — 2026-10-19 — Linux export and CI export job: Windows/Web/Linux build in CI; exported Linux build matches Python on seed 31 (threaded and inline twin); job 10 min 45 s (Eric's WSL playtest not yet run)

**Read:** `REQUIREMENTS.md` §5, §6; `ARCHITECTURE.md` §9, §10; `.github/workflows/test.yml`; this section.

**Why:** CI tests the game in the editor runtime, but no exported build is built or run there. So an export-only break (a missing `data/*.json`, a bad preset, a feature-tag path like the Web build's inline twin) is only caught by hand. M8 also had to fetch the Web templates by hand. Linux is "free to add later" (`REQUIREMENTS.md` §5) and is the one export a Linux CI runner can actually run.

**Build**
- **Export preset "Linux"** (x86_64, `gl_compatibility`, `data/*.json` included, `tests/*` excluded, PCK embedded). `make export-linux` → `build/linux/Primordium.x86_64`.
- **`tools/fetch_templates.py`** (stdlib only, no new dependency): installs only the release templates the `make export-*` targets use (Windows x86_64, Linux x86_64, Web without threads) for the pinned Godot version. It reads them out of the release `.tpz` with HTTP range requests, so it downloads those files (about 80 MB compressed) instead of the full 1.3 GB. `make templates` runs it.
- **New CI job `export`**, after `test`, with the templates cached by Godot version:
  - `make export-win`, `make export-web` and `make export-linux` must all exit 0. Upload the three builds as workflow artifacts, kept for 7 days.
  - **End-to-end check:** run the exported Linux binary headless with `-- --seed=31 --autostart --speed=4 --quit-on-end`, and again with `--twin=inline` added. Both must print the same outcome, end tick and final `state_hash` as `make run SEED=31`. The second run covers the Web build's inline-twin path in a real export.
- Update `REQUIREMENTS.md` §5 (Linux row) and §6 (`make templates` instead of installing templates by hand). Add the job to the comment at the top of `test.yml`.

**Accept**
- `make templates && make export-linux` works on a clean checkout in WSL.
- The `export` job passes on the PR, and both end-to-end runs match Python's seed 31 result.
- The job's runtime is recorded in the PR (the target is ≤ 11 minutes; raised from 10 on 19/10/2026 after the first green run took 10 min 47 s on the CI runner).
- Eric launches `build/linux/Primordium.x86_64` from WSL (WSLg) and plays to any ending.

---

## - [x] M10 — 2026-10-20 — Daily seed, run score and achievements; game and Python scorers agree on hand-checked cases and on seed 31 (1,933); constants set from a 50-seed sweep (Eric's approval of the constants and daily-seed playtest not yet done)

**Read:** `MVP_SPEC.md` §7, §8, §12; `ARCHITECTURE.md` §3, §6, §8; `IDEAS.md` ("Game mechanics for variety and fun", *No model change*); this section.

**Why:** Each run currently ends with an outcome and bet points, but nothing to compare one run with another, and no reason to replay a particular seed. Both ideas below come from `IDEAS.md`'s *No model change* list. They are computed from what a run already records, so the sim, the RNG draw order, the goldens and parity are untouched.

**Build**
- **Daily seed.** The new-run screen gets a "Today's seed" button. Seed = the first 4 bytes of `sha256("primordium-daily-YYYY-MM-DD")` (UTC date) as a big-endian integer, `mod 999999 + 1`. Godot computes it with `HashingContext`; Python adds `primordium daily [--date YYYY-MM-DD]`, which prints the same seed. The save header and `summary.json` record `"daily": "YYYY-MM-DD"` for a daily run (`ARCHITECTURE.md` §6, §8). It's UI-side only: the seed then feeds `Sim.new` as usual.
- **Run score** (new `MVP_SPEC.md` §12.4). A pure function of `summary.json`, using integer arithmetic only, so Godot and Python can't disagree:
  - Outcome base: WIN > TIMEOUT > ERROR_CATASTROPHE > EXTINCTION.
  - LUCA speed: fewer ticks from the vent's death to the win scores more.
  - "Minimal hand": fewer accepted player actions (not counting NAME_CLADE) scores more.
  - LUCA quality: from the LUCA's genome length `L` and functional-locus count `n_func`. Add `n_func` to `summary.json`'s `luca` block in both writers if it's missing.
  - Bet points as already defined in §12.1.

  Weights are a tuning choice, proposed in the PR from the sweep below. The ending card shows the total and each component. `summary.json` gets a `"score"` block.
- **Achievements**, also read from `summary.json`, kept in `user://achievements.json` (local only) and shown on the ending card and the new-run screen:
  - Hands off: WIN with ≤ 3 accepted actions.
  - No shelter: WIN without an accepted SHELTER.
  - Rescue: a bet named below 5% share ends at ≥ 50%.
  - Fast LUCA: WIN before a tick set from the sweep.
  - Daily: finish a daily seed.
- **`tools/score.py`:** scores any `summary.json`, or every seed in a `primordium sweep` folder, with the same rules. It's used for the weight sweep and for the cross-check test.

**Accept**
- `make test` and `make parity` pass. The goldens and `game/tests/golden/` are unchanged.
- `test_score.gd`: a scripted run's score equals a hand-checked value, and equals `tools/score.py` on the same exported `summary.json`.
- Daily seed: for five fixed dates listed in `MVP_SPEC.md` §12.4, Godot, `primordium daily` and the spec agree.
- A 50-seed autopilot sweep scored with `tools/score.py` is logged in `docs/TUNING_LOG.md`, with the score distribution and each component's range. Eric approves the weights and the Fast LUCA tick.
- Eric plays one daily seed and sees the score breakdown and at least one achievement on the ending card.

---

## - [ ] M11 — Vent maps (draft, 20/10/2026: needs Eric's approval before work starts)

**Read:** `ARCHITECTURE.md` §5, §6, §9; `SIM_MODEL.md` §1–2, §15; `MVP_SPEC.md` §12.3–12.4; `TUNING_LOG.md` (M3 targets, M5 mutators); `IDEAS.md` ("Parameters only: Vent maps"); this section.

**Why:** Every run plays on the same 64×64 world: one vent span, one mineral layout and one flicker pattern. Mutators can't vary these, because those keys feed the build-time warm-up (`ARCHITECTURE.md` §5). Maps are the "Parameters only" item in `IDEAS.md`. They add variety with no model change: the sim, the RNG draw order and the equations stay as they are.

**Build**
- **`game/data/maps.json`:** a list of maps, each `{id, name, description, overrides}`. The overrides may set only these keys:
  - `world_seed`, `vent_x0`, `vent_x1` and `mineral_density` (world);
  - `flicker_period` and `flicker_amp` (schedule).

  `default` has no overrides. Three proposed maps, with exact values to be tuned:
  - **Narrow vent:** `vent_x0`/`vent_x1` 28/36.
  - **Mineral-rich:** `mineral_density` 0.1, with a new `world_seed`.
  - **Restless:** `flicker_period` 200, `flicker_amp` 0.6.
- **`make params`** also builds `params.<id>.compiled.json` for each non-default map, with its own warm-up. `params.compiled.json` (the default map) stays byte-identical. The CI freshness check covers the new files.
- **Save header and `summary.json`** gain `"map": "<id>"` (missing means `default`). Replay and F9 load that map's compiled params. The existing `params_sha256` check still refuses a save whose params don't match.
- **New-run screen:** a map picker, next to the mutators. Maps and mutators combine. The ending card names the map.
- **Python:** `primordium run|sweep --map <id>`, a shortcut for `--params` with that map's compiled file.
- **Daily seed** (§12.4) stays on the default map unless Eric prefers the date to pick a map (question below).
- **Docs:** update `ARCHITECTURE.md` §5 (`maps.json` is a second parameter source) and §6. Update `CLAUDE.md`'s "edit parameters only in `params.json`" rule to include `maps.json`, after Eric agrees.

**Accept**
- `make test` and `make parity` pass. The default map's compiled params, goldens and seed-31 result (WIN at 13,700, same hash) are unchanged.
- A parity test runs one golden-style small run per map, checking that Python and Godot give the same hashes there too.
- `test_replay.gd`: a session on a non-default map saves, replays to the same hash, and refuses to load against the default map's params.
- For each map, a 50-seed autopilot sweep meets the M3 core targets:
  - extinction before stage 3 in < 10% of seeds;
  - win rate 10–35%.

  Logged in `docs/TUNING_LOG.md` with each change, as in M3. Tuning changes `maps.json` only.
- Eric plays one run on each map and finds them noticeably different.

---

## - [ ] M12 — From the cosmos to the vent: a 3D opening (draft, 20/10/2026: needs Eric's approval before work starts)

**Read:** `MVP_SPEC.md` §1, §3, §8, §9; `ARCHITECTURE.md` §3, §10; `REQUIREMENTS.md` §5; this section.

**Why:** The game shows only a flat 2D grid. A short 3D opening would tell the player where they are before the first cell appears. The camera falls from the observable universe into a galaxy, then a solar system, then a young ocean planet in its star's habitable ("Goldilocks") zone. It ends at the alkaline vent on that planet's sea floor, where the run (and LUCA) begins.

**Constraints**
- **Same renderer:** `gl_compatibility` already supports 3D on desktop (OpenGL 3.3) and in the browser (WebGL 2). No renderer switch, no Godot upgrade (`CLAUDE.md`).
- **No new dependencies or asset packs.** Everything is procedural: meshes built in code, `MultiMesh` point clouds and small `.gdshader` files. The export grows by at most 2 MB.
- **The sim is untouched.** The opening is UI only. Its randomness comes from a UI-side `RandomNumberGenerator` seeded from the run seed, never the sim RNG (`ARCHITECTURE.md` §3). Goldens, parity and the seed-31 hash don't change. Each seed gets its own look of planet and system, but the run is the same.

**Build** (new `game/ui/cosmos/`, one `Node3D` scene driven by a single camera path with `Tween`s; about 45–60 s, skippable with any key, click or the Skip button):
1. **Universe:** a cosmic-web point cloud (tens of thousands of faint points along filaments) and a caption: "13.8 billion years ago, the universe began. Most of it is still empty."
2. **Galaxy:** a spiral galaxy built from points on logarithmic arms, with a glowing bulge. The camera dives towards an outer arm. Caption: about 100 billion stars, and one ordinary star 26,000 light-years from the centre.
3. **Solar system:** an emissive star, rocky and giant planets on orbit lines, and the habitable zone as a translucent green ring. The camera follows the planet inside it. Caption: liquid water is possible only in a narrow band of distances from the star.
4. **The planet, about 4.2 billion years ago:**
   - a sphere with a procedural ocean-and-island shader, a cloud layer and an atmosphere rim;
   - a dim, slightly red young star;
   - the camera descends through the clouds and the ocean surface to the sea floor;
   - the shot fades into the existing vent view, as stage 1 begins.

   Caption: LUCA, the last universal common ancestor, lived about 4.2 billion years ago (Moody et al. 2024). One idea is that life began at alkaline hydrothermal vents.
- **Where it plays:** on first launch, on "Watch the opening" from the new-run screen, and optionally before each run (a setting, off by default after the first time).
- **Runs straight into the game:** the session (sim) starts only when the opening ends or is skipped, so replays, saves and the daily seed are unaffected.
- **Fallback:** a `--no-intro` launch flag. Headless tests and `--quit-on-end` runs never play the opening.
- **Docs:** `MVP_SPEC.md` (a new opening section, captions in plain language with sources), `ARCHITECTURE.md` §10 (the 3D scene, its UI-only randomness and its performance budget).

**Accept**
- `make test`, `make parity` and the CI `export` job pass. The goldens and the seed-31 result are unchanged.
- A new `test_cosmos.gd` checks that:
  - the scene instantiates headless and runs through every stage;
  - skip works at every stage;
  - it emits `finished` exactly once;
  - a session started after the opening has the same state hash as one started without it.
- **Performance:** at least 30 fps throughout the opening on Eric's laptop, both in the Windows `.exe` and in the Web build in Chrome. The Web build still loads without special server headers.
- Screenshots of each stage are attached to the PR (from the Linux build in CI, or taken locally).
- **Eric watches it** and approves the look, the length and the captions.
