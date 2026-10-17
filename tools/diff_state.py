"""Compare two dump_state() JSON files and print the first differing quantity (ARCHITECTURE §9).

Usage:
  diff_state.py GODOT_DUMP.json [PYTHON_DUMP.json]

With one argument, the Python side is regenerated: the golden run for the dump's seed
(game/tests/golden/run_<seed>.json) is replayed in the reference sim up to the dump's tick.
Exit code 0 if the dumps match, 1 at the first difference.
"""

import json
import sys
from pathlib import Path

from primordium_sim import params as P
from primordium_sim.sim import Sim
from primordium_sim.state import b64_to_arr, f64_to_hex

ROOT = Path(__file__).resolve().parents[1]
GOLDEN = ROOT / "game" / "tests" / "golden"
FIELDS = ("H2", "CO2", "ALK", "HEAT", "ORG")
INT_COLS = ("cell_id", "node", "x", "y", "L", "loci", "gen", "shelter_until")
FLOAT_COLS = ("energy", "mass", "p", "q", "h", "r", "s", "m")
SCALARS = ("tick", "rng", "next_cell_id", "next_node_id", "named_count", "streak_start",
           "err_cat_count", "outcome", "cooldown_ready", "zones")


def python_dump(seed: int, tick: int) -> dict:
    g = json.loads((GOLDEN / f"run_{seed}.json").read_text())
    sim = Sim(P.load(GOLDEN / g["params"]), seed)
    for evt in g["events"]:
        sim.schedule_event(evt)
    while sim.tick < tick and sim.outcome == 0:
        sim.step()
    return sim.dump_state()


def first_diff(a: dict, b: dict) -> str | None:
    """a = Godot, b = Python. Returns a description of the first difference, or None."""
    if a["tick"] != b["tick"]:
        return f"tick: godot {a['tick']} vs python {b['tick']}"
    for name in FIELDS:
        fa, fb = b64_to_arr(a["fields"][name]), b64_to_arr(b["fields"][name])
        if len(fa) != len(fb):
            return f"field {name}: size {len(fa)} vs {len(fb)}"
        for i, (x, y) in enumerate(zip(fa.tolist(), fb.tolist(), strict=True)):
            if f64_to_hex(x) != f64_to_hex(y):
                return f"field {name}[{i}]: godot {x!r} ({f64_to_hex(x)}) vs python {y!r} ({f64_to_hex(y)})"
    ca, cb = a["cells"], b["cells"]
    if len(ca["cell_id"]) != len(cb["cell_id"]):
        return f"living cells: godot {len(ca['cell_id'])} vs python {len(cb['cell_id'])}"
    cols = {**{c: (ca[c], cb[c]) for c in INT_COLS},
            **{c: (b64_to_arr(ca[c]).tolist(), b64_to_arr(cb[c]).tolist()) for c in FLOAT_COLS}}
    for k in range(len(ca["cell_id"])):
        for col, (xa, xb) in cols.items():
            same = f64_to_hex(xa[k]) == f64_to_hex(xb[k]) if col in FLOAT_COLS else xa[k] == xb[k]
            if not same:
                return (f"cell #{k} (python cell_id {cb['cell_id'][k]}) {col}: "
                        f"godot {xa[k]!r} vs python {xb[k]!r}")
    for key in SCALARS:
        if a[key] != b[key]:
            return f"{key}: godot {a[key]!r} vs python {b[key]!r}"
    return None


def main(argv: list[str]) -> int:
    if not 1 <= len(argv) <= 2:
        print(__doc__, file=sys.stderr)
        return 2
    a = json.loads(Path(argv[0]).read_text())
    b = json.loads(Path(argv[1]).read_text()) if len(argv) == 2 else python_dump(a["seed"], a["tick"])
    diff = first_diff(a, b)
    if diff is None:
        print(f"diff_state: identical at tick {a['tick']}")
        return 0
    print(f"diff_state: first difference at tick {a['tick']}: {diff}")
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
