"""M3 tuning harness: run the acceptance suites over many seeds and score the targets.

Not part of the simulation core. Policies act only through Sim.queue_event, as the UI will.

  python -m primordium_sim.tuning --seeds 1:50 --jobs 32 --out ../runs/tuning/<tag> [--set k=v ...]
      [--suites autopilot,knockout,errthresh,shelter] [--params path] [--shelter-tiebreak oldest|youngest]

Writes results.csv (one row per suite x seed) and targets.json (the six M3 targets).
"""

import argparse
import csv
import json
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

from . import params as P
from .events import SHELTER
from .sim import Sim
from .stats import OUTCOME_NAMES, RUNNING

# M3 controls (MILESTONES.md): overrides on top of the candidate params.
SUITES: dict[str, dict] = {
    "autopilot": {},
    "knockout": {"init_q": 0.0, "trait_mut_scale": 0.0},
    "errthresh": {"init_r": 0.0, "L_init": 40},
    "shelter": {},
}
SHELTER_FROM = 6000
SHELTER_N = 50
P_CHECK_TICK = 3000


def shelter_policy(sim: Sim, tiebreak: str = "youngest") -> None:
    """Shelter the 50 highest-q cells whenever the cooldown allows, from tick 6,000.

    q clamps at 1.0, so after the crossing most cells tie; `tiebreak` picks the lowest
    (oldest) or highest (youngest) cell_id among equal q. Youngest is the M3
    acceptance policy (Eric, 17/10/2026): oldest re-shelters the same cells forever.
    """
    c = sim.cells
    if sim.tick < SHELTER_FROM or sim.tick < sim.cooldown_ready[SHELTER] or len(c) == 0:
        return
    sign = 1 if tiebreak == "oldest" else -1
    top = sorted(range(len(c)), key=lambda k: (-c.q[k], sign * c.cell_id[k]))[:SHELTER_N]
    sim.queue_event({"type": SHELTER, "cell_ids": [c.cell_id[k] for k in top]})


def run_case(args: tuple) -> dict:
    suite, seed, params_path, overrides, ts_dir, tiebreak = args
    p = P.load(params_path)
    over = {**overrides, **SUITES[suite]}
    if over:
        p = p.with_values(**over)
    t0 = time.perf_counter()
    sim = Sim(p, seed)
    shelter = suite == "shelter"
    while sim.outcome == RUNNING:
        if shelter:
            shelter_policy(sim, tiebreak)
        sim.step()
    if ts_dir:
        with open(f"{ts_dir}/{suite}_{seed}.csv", "w", newline="") as f:
            wr = csv.DictWriter(f, fieldnames=list(sim.stats_history[0]))
            wr.writeheader()
            wr.writerows(sim.stats_history)
    rows = {r["tick"]: r for r in sim.stats_history}
    at = rows.get(P_CHECK_TICK)
    last = sim.stats_history[-1]
    return {
        "suite": suite, "seed": seed, "outcome": OUTCOME_NAMES[sim.outcome], "end_tick": sim.tick,
        "stage_at_end": last["stage"], "mean_p_3000": at["mean_p"] if at else "",
        "pop": last["pop"], "median_p": last["median_p"], "median_q": last["median_q"],
        "median_L": last["median_L"], "mean_func_frac": last["mean_func_frac"],
        "median_gen": last["median_gen"], "max_streak": max(r["streak_gens"] for r in sim.stats_history),
        "mean_r": last["mean_r"], "mean_L": last["mean_L"],
        "mu_x_L": (sim.K.mu_max - last["mean_r"] * (sim.K.mu_max - sim.K.mu_min)) * last["mean_L"],
        "seconds": round(time.perf_counter() - t0, 1),
    }


def score(rows: list[dict], stage2_end: int) -> dict:
    by: dict[str, list[dict]] = {}
    for r in rows:
        by.setdefault(r["suite"], []).append(r)
    out: dict = {}

    def frac(xs, pred):
        return sum(1 for x in xs if pred(x)) / len(xs) if xs else None

    if "autopilot" in by:
        a = by["autopilot"]
        out["1_extinct_before_stage3"] = frac(a, lambda r: r["outcome"] == "EXTINCTION"
                                              and r["end_tick"] < stage2_end)
        out["2_win_rate"] = frac(a, lambda r: r["outcome"] == "WIN")
        out["3_mean_p_gt_half_at_3000"] = frac(a, lambda r: r["mean_p_3000"] != "" and r["mean_p_3000"] > 0.5)
        out["autopilot_outcomes"] = {k: frac(a, lambda r, k=k: r["outcome"] == k) for k in OUTCOME_NAMES[1:]}
    if "knockout" in by:
        out["4_knockout_extinct_stage3"] = frac(by["knockout"], lambda r: r["outcome"] == "EXTINCTION"
                                                and r["stage_at_end"] == 3)
    if "errthresh" in by:
        out["5_errthresh_err_cat"] = frac(by["errthresh"], lambda r: r["outcome"] == "ERROR_CATASTROPHE")
        out["errthresh_outcomes"] = {k: frac(by["errthresh"], lambda r, k=k: r["outcome"] == k)
                                     for k in OUTCOME_NAMES[1:]}
    if "shelter" in by and "autopilot" in by:
        out["6_shelter_gain_pp"] = 100 * (frac(by["shelter"], lambda r: r["outcome"] == "WIN")
                                          - out["2_win_rate"])
    checks = {
        "1_extinct_before_stage3": lambda v: v < 0.10,
        "2_win_rate": lambda v: 0.10 <= v <= 0.35,
        "3_mean_p_gt_half_at_3000": lambda v: v >= 0.80,
        "4_knockout_extinct_stage3": lambda v: v >= 0.95,
        "5_errthresh_err_cat": lambda v: v >= 0.80,
        "6_shelter_gain_pp": lambda v: v >= 10.0,
    }
    out["pass"] = {k: f(out[k]) for k, f in checks.items() if out.get(k) is not None}
    return out


def parse_set(items: list[str], p: P.Params) -> dict:
    out: dict = {}
    for item in items:
        k, _, v = item.partition("=")
        if k not in p.values:
            raise SystemExit(f"unknown key {k}")
        out[k] = int(v) if k in p.int_keys else float(v)
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seeds", default="1:50")
    ap.add_argument("--jobs", type=int, default=8)
    ap.add_argument("--params", default=str(P.default_path()))
    ap.add_argument("--set", nargs="*", default=[])
    ap.add_argument("--suites", default=",".join(SUITES))
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--shelter-tiebreak", choices=["oldest", "youngest"], default="youngest")
    ap.add_argument("--mutators", default="", help="comma-separated mutator ids (MVP_SPEC §12.3)")
    a = ap.parse_args(argv)
    lo, _, hi = a.seeds.partition(":")
    seeds = range(int(lo), int(hi or lo) + 1)
    base = P.load(a.params)
    mut = [m for m in a.mutators.split(",") if m]
    over = {**P.mutator_overrides(mut), **parse_set(a.set, base)}
    suites = a.suites.split(",")
    # Longest jobs first so the pool drains evenly.
    order = {"autopilot": 0, "shelter": 1, "errthresh": 2, "knockout": 3}
    ts_dir = a.out / "ts"
    ts_dir.mkdir(parents=True, exist_ok=True)
    jobs = [(s, sd, a.params, over, str(ts_dir), a.shelter_tiebreak)
            for s in sorted(suites, key=order.get) for sd in seeds]
    # Results are appended to partial.jsonl as they finish; a rerun skips cases already done.
    partial = a.out / "partial.jsonl"
    done = [json.loads(line) for line in partial.read_text().splitlines()] if partial.exists() else []
    have = {(r["suite"], r["seed"]) for r in done}
    todo = [j for j in jobs if (j[0], j[1]) not in have]
    t0 = time.perf_counter()
    with ProcessPoolExecutor(max_workers=a.jobs) as ex, partial.open("a") as f:
        futs = [ex.submit(run_case, j) for j in todo]
        for fut in as_completed(futs):
            r = fut.result()
            f.write(json.dumps(r) + "\n")
            f.flush()
            done.append(r)
    key = {(s, sd): i for i, (s, sd, *_rest) in enumerate(jobs)}
    rows = sorted(done, key=lambda r: key[(r["suite"], r["seed"])])
    with (a.out / "results.csv").open("w", newline="") as f:
        wr = csv.DictWriter(f, fieldnames=list(rows[0]))
        wr.writeheader()
        wr.writerows(rows)
    sc = score(rows, base.values["stage2_end"])
    sc["overrides"] = over
    sc["shelter_tiebreak"] = a.shelter_tiebreak
    sc["mutators"] = mut
    sc["params_sha256"] = base.compiled_sha256
    sc["seeds"] = a.seeds
    sc["wall_seconds"] = round(time.perf_counter() - t0)
    (a.out / "targets.json").write_text(json.dumps(sc, indent=1) + "\n")
    print(json.dumps(sc, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
