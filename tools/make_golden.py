"""Write golden files for parity tests into game/tests/golden/ (ARCHITECTURE §9).

- rng.json: first 1,000 next_u32() per seed, plus 100 uniform(), 100 irwin_hall() and 100 randint(n).
- floats.json: 1,000 doubles (negatives, subnormals, ±0) as hex and as a base64 array, plus the
  results of + × ÷ sqrt computed in Python, so Godot checks decoding *and* IEEE arithmetic.
- params_small.compiled.json + run_<seed>.json (seeds 1-3): the small override world with a
  scripted event log touching all four event types; state_hash every 10 ticks, final Newick, outcome.
- map_<id>.json for every vent map (MILESTONES M11): the same scripted run (seed 1) on that map's
  shipped compiled params with the short schedule below, so parity also covers each map's world.

Usage: make_golden.py [rng|floats|run|maps|all]
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

from primordium_sim import params as P
from primordium_sim.events import NAME_CLADE, RELOCATE, SHELTER, STRESS
from primordium_sim.rng import Rng
from primordium_sim.sim import Sim
from primordium_sim.state import arr_to_b64, f64_to_hex

ROOT = Path(__file__).resolve().parents[1]
GOLDEN = ROOT / "game" / "tests" / "golden"
sys.path.insert(0, str(ROOT / "tools"))
import build_params as B  # noqa: E402

# ARCHITECTURE §9: small override world for the run goldens.
SMALL = {"grid_w": 16, "grid_h": 16, "vent_x0": 6, "vent_x1": 10, "n_init": 30, "stage1_end": 100,
         "stage2_end": 200, "wane_ticks": 100, "max_ticks": 400}
RUN_SEEDS = (1, 2, 3)
# Map goldens: the shipped 64x64 world of each map, with a schedule short enough to pass through
# all stages in 800 ticks, with stage 2 long enough for the default flicker to switch twice and
# Restless's four times. Schedule keys don't touch the warm-up.
MAP_SCHEDULE = {"stage1_end": 100, "stage2_end": 600, "wane_ticks": 100, "max_ticks": 800}
MAP_SEED = 1
HASH_EVERY = 10
RNG_SEEDS = (0, 1, 42, 123456789)
RANDINT_NS = (1, 2, 3, 7, 49, 100, 3000, 2**31)


def write_json(name: str, doc: dict) -> None:
    GOLDEN.mkdir(parents=True, exist_ok=True)
    (GOLDEN / name).write_text(json.dumps(doc, indent=0, separators=(",", ":")) + "\n")
    print(f"make_golden: wrote {GOLDEN / name}")


def make_rng() -> None:
    seeds = []
    for s in RNG_SEEDS:
        r = Rng(s)
        state0 = r.get_state()
        u32 = [r.next_u32() for _ in range(1000)]
        r = Rng(s)
        uni = [f64_to_hex(r.uniform()) for _ in range(100)]
        r = Rng(s)
        ih = [f64_to_hex(r.irwin_hall()) for _ in range(100)]
        r = Rng(s)
        ri = [[n, r.randint(n)] for n in RANDINT_NS for _ in range(13)]
        seeds.append({"seed": s, "state0": state0, "next_u32": u32, "uniform": uni,
                      "irwin_hall": ih, "randint": ri, "state_end": r.get_state()})
    write_json("rng.json", {"format": 1, "seeds": seeds})


def _bits_to_f64(bits: int) -> float:
    return struct.unpack("<d", struct.pack("<Q", bits))[0]


def _sample_doubles() -> list[float]:
    fixed = [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 0.1, -0.1, 1 / 3, 2.0**-1022, -(2.0**-1022),
             _bits_to_f64(1), -_bits_to_f64(1), _bits_to_f64(0x000FFFFFFFFFFFFF),
             -_bits_to_f64(0x000FFFFFFFFFFFFF), sys.float_info.max, -sys.float_info.max,
             4294967295.0, 2.0**53, 2.0**53 + 2.0, np.nextafter(1.0, 2.0), np.nextafter(1.0, 0.0)]
    r = Rng(20261006)
    out = [float(x) for x in fixed]
    while len(out) < 1000:
        kind = len(out) % 4
        hi, lo = r.next_u32(), r.next_u32()
        if kind == 0:  # arbitrary finite bit pattern
            bits = (hi << 32) | lo
            if (bits >> 52) & 0x7FF == 0x7FF:
                continue
        elif kind == 1:  # subnormal, either sign
            bits = ((hi & 0x800FFFFF) << 32) | lo
        elif kind == 2:  # model-scale values in (-4, 4)
            out.append((r.uniform() - 0.5) * 8.0)
            continue
        else:  # values in [0, 1)
            out.append(r.uniform())
            continue
        out.append(_bits_to_f64(bits))
    return out[:1000]


def make_floats() -> None:
    xs = np.array(_sample_doubles(), dtype=np.float64)
    ys = np.roll(xs, -1)
    with np.errstate(all="ignore"):
        add, mul = xs + ys, xs * ys
        div = np.where(ys != 0.0, xs / np.where(ys != 0.0, ys, 1.0), 0.0)
        sq = np.sqrt(np.abs(xs))
    write_json("floats.json", {
        "format": 1,
        "hex": [f64_to_hex(x) for x in xs],
        "b64": arr_to_b64(xs),
        "add": [f64_to_hex(x) for x in add],
        "mul": [f64_to_hex(x) for x in mul],
        "div": [f64_to_hex(x) for x in div],
        "sqrt_abs": [f64_to_hex(x) for x in sq],
    })


def script_event(sim: Sim) -> dict | None:
    """The scripted player for the run goldens: accepted and rejected events of every type."""
    ids = sim.cells.cell_id
    t = sim.tick
    if t == 20:
        return {"type": SHELTER, "cell_ids": ids[:5]}
    if t == 25:
        return {"type": SHELTER, "cell_ids": ids[:1]}  # rejected: cooldown
    if t == 30:
        return {"type": RELOCATE, "cell_ids": ids[:2], "x": 16, "y": 0}  # rejected: bounds
    if t == 40:
        return {"type": RELOCATE, "cell_ids": ids[:8], "x": 3, "y": 12}
    if t == 60:
        return {"type": STRESS, "x": 8, "y": 10}
    if t == 80:
        return {"type": NAME_CLADE, "cell_ids": ids[:1], "name": "Vent clade"}  # space -> _
    if t == 90:
        return {"type": NAME_CLADE, "cell_ids": [999_999], "name": "ghost"}  # rejected: no cells
    if t == 150:
        return {"type": STRESS, "x": 2, "y": 2}  # rejected: cooldown
    if t == 250 and ids:
        return {"type": NAME_CLADE, "cell_ids": ids[-3:], "name": "Late(one)"}
    return None


def small_params_doc() -> dict:
    raw = json.loads((ROOT / "game" / "data" / "params.json").read_text())
    return B.compile_params(raw, "golden-small", SMALL)


def make_runs() -> None:
    doc = small_params_doc()
    GOLDEN.mkdir(parents=True, exist_ok=True)
    B.write_compiled(doc, GOLDEN / "params_small.compiled.json")
    print(f"make_golden: wrote {GOLDEN / 'params_small.compiled.json'}")
    params = P.from_compiled(doc)
    for seed in RUN_SEEDS:
        write_json(f"run_{seed}.json", {"format": 1, "seed": seed, "params": "params_small.compiled.json",
                                        **scripted_run(params, seed)})


def scripted_run(params: P.Params, seed: int) -> dict:
    sim = Sim(params, seed)
    hashes = [[0, sim.state_hash()]]
    while sim.outcome == 0:
        evt = script_event(sim)
        if evt is not None:
            sim.queue_event(evt)
        sim.step()
        if sim.tick % HASH_EVERY == 0 or sim.outcome != 0:
            hashes.append([sim.tick, sim.state_hash()])
    log = sim.event_log
    return {
        "events": [{k: v for k, v in e.items() if k not in ("accepted", "reason")} for e in log],
        "results": [[e["accepted"], e["reason"]] for e in log],
        "hashes": hashes, "final_tick": sim.tick, "outcome": sim.outcome_name,
        "luca_node": sim.luca_node, "newick": sim.export_newick(),
        "final_hash": sim.state_hash(),
    }


def make_maps() -> None:
    for m in P.load_maps():
        params = P.load(P.map_path(m["id"]))
        write_json(f"map_{m['id']}.json", {
            "format": 1, "seed": MAP_SEED, "map": m["id"], "params_sha256": params.compiled_sha256,
            "schedule": MAP_SCHEDULE, **scripted_run(params.with_values(**MAP_SCHEDULE), MAP_SEED)})


def main(argv: list[str]) -> int:
    what = argv[0] if argv else "all"
    if what in ("run", "all"):
        make_runs()
    if what in ("maps", "all"):
        make_maps()
    if what in ("rng", "all"):
        make_rng()
    if what in ("floats", "all"):
        make_floats()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
