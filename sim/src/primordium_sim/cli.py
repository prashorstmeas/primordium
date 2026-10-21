"""Command-line entry point: primordium run | sweep | daily.

  primordium run --seed N [--ticks T] [--events file.json] [--map ID | --params path] [--set k=v ...]
                 --out DIR
  primordium sweep --seeds A:B [--jobs J] [--ticks T] [--map ID | --params path] [--set k=v ...] --out DIR
  primordium daily [--date YYYY-MM-DD]

`run` writes timeseries.csv, tree.nwk and summary.json (ARCHITECTURE §8). `sweep` runs seeds
A..B inclusive in parallel, writes those three files per seed under seed<N>/, plus sweep.csv.
`--map` picks a vent map's compiled params (game/data/maps.json; default: the default map).
`daily` prints the seed of the day (UTC date by default; MVP_SPEC §12.4).
`--set` overrides values that don't change the world build (e.g. init_q=0); use
tools/build_params.py --set for grid, vent, minerals or warm-up changes.
"""

import argparse
import csv
import datetime as dt
import json
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from . import params as P
from . import score as S
from .phylogeny import NODE_TRAITS
from .sim import Sim
from .stats import COLUMNS

SWEEP_COLUMNS = ("seed", "outcome", "end_tick", "pop", "median_gen", "median_p", "median_q", "median_L",
                 "mean_func_frac", "luca_node", "luca_gen", "luca_birth_tick", "seconds")


def parse_set(items: list[str], p: P.Params) -> dict[str, int | float]:
    out: dict[str, int | float] = {}
    for item in items:
        k, sep, val = item.partition("=")
        if not sep or k not in p.values:
            raise SystemExit(f"--set: unknown or malformed '{item}'")
        out[k] = int(val) if k in p.int_keys else float(val)
    return out




def load_events(path: Path) -> list[dict]:
    doc = json.loads(path.read_text())
    return list(doc["events"] if isinstance(doc, dict) else doc)


def luca_info(sim: Sim) -> dict | None:
    if sim.luca_node < 0:
        return None
    ph = sim.phylo
    i = ph.index[sim.luca_node]
    return {"id": sim.luca_node, "gen": ph.gen[i], "birth_tick": ph.birth_tick[i],
            "traits": dict(zip(NODE_TRAITS, ph.traits[i], strict=True)), "L": ph.L[i],
            "n_func": ph.n_func[i], "func_frac": ph.n_func[i] / ph.L[i] if ph.L[i] else 0.0}


def write_outputs(sim: Sim, out: Path, seconds: float, overrides: dict, map_id: str = P.DEFAULT_MAP) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    with (out / "timeseries.csv").open("w", newline="") as f:
        wr = csv.DictWriter(f, fieldnames=COLUMNS)
        wr.writeheader()
        wr.writerows(sim.stats_history)
    (out / "tree.nwk").write_text(sim.export_newick() + "\n")
    summary = {
        "seed": sim.seed,
        "map": map_id,
        "params_sha256": sim.params.compiled_sha256,
        "overrides": overrides,
        "outcome": sim.outcome_name,
        "end_tick": sim.tick,
        "vent_off_tick": sim.params.values["stage2_end"] + sim.params.values["wane_ticks"],
        "luca": luca_info(sim),
        "final": sim.stats_history[-1] if sim.stats_history else None,
        "events": sim.event_log,
        "state_hash": sim.state_hash(),
        "seconds": round(seconds, 2),
    }
    (out / "summary.json").write_text(json.dumps(summary, indent=1) + "\n")
    return summary


def run_one(seed: int, ticks: int | None, params_path: str | None, sets: list[str], out: Path,
            event_list: list[dict] | None = None, map_id: str = P.DEFAULT_MAP) -> dict:
    p = P.load(params_path or P.map_path(map_id))
    overrides = parse_set(sets, p)
    if overrides:
        p = p.with_values(**overrides)
    t0 = time.perf_counter()
    sim = Sim(p, seed)
    for evt in event_list or []:
        sim.schedule_event(evt)
    sim.run(ticks)
    return write_outputs(sim, out, time.perf_counter() - t0, overrides, map_id)


def _sweep_job(args: tuple) -> dict:
    seed, ticks, params_path, sets, out, map_id = args
    s = run_one(seed, ticks, params_path, sets, out / f"seed{seed}", map_id=map_id)
    fin = s["final"] or {}
    luca = s["luca"] or {}
    return {"seed": seed, "outcome": s["outcome"], "end_tick": s["end_tick"],
            **{k: fin.get(k, "") for k in SWEEP_COLUMNS[3:9]},
            "luca_node": luca.get("id", ""), "luca_gen": luca.get("gen", ""),
            "luca_birth_tick": luca.get("birth_tick", ""), "seconds": s["seconds"]}


def parse_seeds(spec: str) -> list[int]:
    a, sep, b = spec.partition(":")
    lo, hi = int(a), int(b) if sep else int(a)
    if hi < lo:
        raise SystemExit(f"--seeds {spec}: end before start")
    return list(range(lo, hi + 1))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="primordium", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd")
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--ticks", type=int, default=None,
                        help="stop after T ticks (default: run to an ending)")
    common.add_argument("--params", default=None,
                        help="compiled params (default: game/data/params.compiled.json)")
    common.add_argument("--map", default=P.DEFAULT_MAP, metavar="ID",
                        help="vent map id from game/data/maps.json (default: default)")
    common.add_argument("--set", nargs="*", default=[], metavar="KEY=VALUE")
    common.add_argument("--out", type=Path, required=True)
    r = sub.add_parser("run", parents=[common], help="one run")
    r.add_argument("--seed", type=int, required=True)
    r.add_argument("--events", type=Path, default=None, help="event log JSON (ARCHITECTURE §6)")
    s = sub.add_parser("sweep", parents=[common], help="many seeds in parallel")
    s.add_argument("--seeds", required=True, help="A:B inclusive")
    s.add_argument("--jobs", type=int, default=1)
    d = sub.add_parser("daily", help="print the seed of the day")
    d.add_argument("--date", type=dt.date.fromisoformat, default=None,
                   help="YYYY-MM-DD (default: today, UTC)")
    args = ap.parse_args(argv)

    if args.cmd == "daily":
        print(S.daily_seed(args.date or S.today_utc()))
        return 0

    if args.cmd in ("run", "sweep"):
        if args.params and args.map != P.DEFAULT_MAP:
            ap.error("use either --map or --params, not both")
        try:
            P.map_path(args.map)
        except KeyError as e:
            ap.error(str(e.args[0]))

    if args.cmd == "run":
        evts = load_events(args.events) if args.events else None
        summ = run_one(args.seed, args.ticks, args.params, args.set, args.out, evts, args.map)
        print(f"seed {args.seed}: {summ['outcome']} at tick {summ['end_tick']} "
              f"({summ['seconds']} s) -> {args.out}")
        return 0
    if args.cmd == "sweep":
        seeds = parse_seeds(args.seeds)
        jobs = [(sd, args.ticks, args.params, args.set, args.out, args.map) for sd in seeds]
        rows: list[dict] = []
        if args.jobs > 1:
            with ProcessPoolExecutor(max_workers=args.jobs) as ex:
                for row in ex.map(_sweep_job, jobs):
                    rows.append(row)
                    print(f"seed {row['seed']}: {row['outcome']} at {row['end_tick']}", flush=True)
        else:
            for job in jobs:
                rows.append(_sweep_job(job))
                print(f"seed {rows[-1]['seed']}: {rows[-1]['outcome']} at {rows[-1]['end_tick']}", flush=True)
        args.out.mkdir(parents=True, exist_ok=True)
        with (args.out / "sweep.csv").open("w", newline="") as f:
            wr = csv.DictWriter(f, fieldnames=SWEEP_COLUMNS)
            wr.writeheader()
            wr.writerows(rows)
        print(f"sweep: {len(rows)} seeds -> {args.out / 'sweep.csv'}")
        return 0
    ap.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
