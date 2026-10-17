# Ideas — parked, out of MVP scope

Ideas that came up during the build and don't belong in M0–M7 (`MVP_SPEC.md` §2). None of these is approved; each would need Eric's sign-off and, for model changes, the full `sim/` → goldens → `game/sim/` → parity cycle.

## Levin: competency and the scaling of goals (17/10/2026)

Source analysis: Michael Levin's basal-cognition work, checked against PubMed abstracts. The MVP's cells are classical replicators with fixed behaviour; these ideas are for the later scales in the full-game vision ("evolution as the single rule at every scale").

### 1. Competency scales as well as variation (design spine for later scales)
TAME (Levin 2022, *Front Syst Neurosci*, PMC8988303) treats biology as a multiscale competency architecture: nested goal-pursuing agents, each built from the layer below. Each scale transition in the game (protocell → colony → organism) could be framed as subagents' goals merging into a larger self, with a visible "goal scale" for the population.

### 2. Heritable setpoints as the bridge to multicellularity
Pio-Lopez et al. 2023 (*Interface Focus*, doi:10.1098/rsfs.2022.0072): in 2D neural cellular automata, evolution scales cell-level metabolic setpoints into tissue-level goals (a positional axis), with robustness to perturbation that wasn't selected for. Minimal version here: make the energy reserve (`e_reserve`) a heritable setpoint and let neighbours share it, so collectives can buffer members.

### 3. Competency hides genome quality (a mechanic and a lesson)
Shreesha & Levin 2023 (*Entropy* 25:131, doi:10.3390/e25010131): when cells can improve their own position before selection, competency masks structural-genome quality and selection shifts to the competency itself (a ratchet). M3 scan 8 showed a player-made version: shelter that can't see genome quality stalled func_frac at 0.76–0.86 (`TUNING_LOG.md`). At a multicellular scale this could be an explicit trade-off: buffering helps now but lets genomes decay. The MVP Timeout card already carries the one-line lesson.

### 4. Competent substrates evolve faster
Hartl, Risi & Levin 2024 (*Entropy* 26:532, doi:10.3390/e26070532): evolving the parameters of competent agents is much faster than evolving the target pattern directly, and generalises better. A later-scale mechanic: the player should feel evolution speed up once the substrate has competency.

### 5. Bioelectric "cognitive glue", and cancer as a shrunken self
Levin 2023 (*Anim Cogn*, doi:10.1007/s10071-023-01780-3): gap-junction bioelectric networks bind cells into larger selves; cut off, cells revert to unicellular goals. Gives a multicellular stage a biologically grounded defection/cancer mechanic in place of a generic public-goods cheater model.

### 6. Ageing as loss of goal-directedness
Pio-Lopez, Hartl & Levin 2025 (*Adv Sci*, doi:10.1002/advs.202509872): in neural cellular automata, ageing emerges after developmental goals are met, without programmed decline; damage speeds it up but isn't the main cause, and stored pattern information can be reactivated for repair. The most defensible route to the "ageing trade-offs" the MVP leaves out.

### 7. Player role at competent scales
The MVP player is "the environment's hand, not a sculptor" (pure selection). If later-scale organisms have competency, the player's tools could shift towards setting signals and goals (setpoints, communication) rather than only applying pressure.

**Low relevance, noted for completeness:** Buckley et al. 2024 (*Entropy* 26:765), "natural induction": adaptation without selection in relaxing physical networks. At most flavour for a pre-biotic chemistry stage.

**Not confirmed in this pass (not cited):** "Darwin's agential materials" (Levin 2023) and "The computational boundary of a self" (Levin 2019). Both are likely relevant; check before using.

## Game mechanics for variety and fun (17/10/2026)

Brainstormed after M4. **Promoted to M5** (MVP_SPEC §12): name as a prediction bet, "History without you", mutators. The rest stay parked here.

### No model change
- **Daily seed and shareable runs.** Everyone plays the same seed each day; compare LUCA quality, finish tick and action count. A save is just the event log, so runs can be shared and watched back. Needs a date → seed rule and, for sharing beyond local files, somewhere to post logs.
- **Score beyond win/loss.** Points for a fast LUCA, few interventions ("minimal hand") and LUCA trait quality; achievements such as "win without shelter" or "rescue a clade from 10 cells". All readable from `summary.json` and the stats history.
- **Field guide.** A codex of trait archetypes the player has seen (leaky harvester, early pumper, high-fidelity long genome), unlocked by inspecting cells.

### Parameters only
- **Vent maps.** Ship a few precompiled worlds with different mineral layouts (`world_seed`), vent widths and flicker periods. Each needs its own warm-up at build time and a re-check of parity and the M3 targets.

### Model changes (need Eric's approval: spec, both implementations, goldens, parity)
- **Mutagen pulse.** A fifth action raising the mutation rate in a disc for N ticks. Real risk/reward: faster adaptation versus the error threshold. Changes `mu` only, so no new RNG draws.
- **Environmental surprises.** Seep bursts or cold snaps drawn from the sim RNG; adds draws, so the draw-order spec changes.
- **Influence budget instead of cooldowns.** Earn points by keeping diversity high and spend them on actions; adds resource management. Cooldown state in the hash changes.
- **Parasites** (Red Queen dynamics) and **horizontal gene transfer**: larger systems, best tied to a later scale.
