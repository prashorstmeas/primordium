"""Score finished runs with the rules in MVP_SPEC §12.4 (primordium_sim.score), the same rules the
game uses (game/ui/score.gd).

Given a summary.json, prints its score breakdown and achievements. Given a sweep folder (seed*/
summary.json), prints one row per seed, then the score distribution and each component's range, and
the WIN-only distribution of ticks from vent-off to LUCA (for the Fast LUCA threshold).

Usage: score.py PATH [--csv]
"""

import argparse
import json
import statistics
import sys
from pathlib import Path

from primordium_sim import score as S

PARTS = ("base", "speed", "hand", "quality", "bets", "total")


def load(path: Path) -> list[tuple[str, dict]]:
    if path.is_file():
        return [(path.parent.name, json.loads(path.read_text()))]
    files = sorted(path.glob("seed*/summary.json"), key=lambda f: int(f.parent.name[4:]))
    if not files:
        sys.exit(f"error: no summary.json or seed*/summary.json under {path}")
    return [(f.parent.name, json.loads(f.read_text())) for f in files]


def quantiles(xs: list[int]) -> str:
    if len(xs) < 2:
        return f"n={len(xs)} {xs}"
    q = statistics.quantiles(xs, n=4, method="inclusive")
    return f"n={len(xs)} min {min(xs)} q1 {q[0]:g} median {q[1]:g} q3 {q[2]:g} max {max(xs)}"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("path", type=Path, help="a summary.json or a sweep folder")
    ap.add_argument("--csv", action="store_true", help="print one CSV row per run only")
    args = ap.parse_args()

    runs = load(args.path)
    rows = []
    for name, summ in runs:
        sc = S.score(summ)
        rows.append((name, summ, sc, S.achievements(summ)))
    print(",".join(("run", "outcome", "end_tick", *PARTS, "achievements")))
    for name, summ, sc, ach in rows:
        cells = (name, summ["outcome"], str(summ["end_tick"]), *(str(sc[p]) for p in PARTS), " ".join(ach))
        print(",".join(cells))
    if args.csv or len(rows) < 2:
        return
    print()
    for p in PARTS:
        print(f"{p:8s} {quantiles([sc[p] for _, _, sc, _ in rows])}")
    wins = [s for _, s, _, _ in rows if s["outcome"] == "WIN"]
    print(f"WIN ticks after vent off: {quantiles([s['end_tick'] - s['vent_off_tick'] for s in wins])}")
    print(f"WIN total: {quantiles([sc['total'] for _, s, sc, _ in rows if s['outcome'] == 'WIN'])}")


if __name__ == "__main__":
    main()
