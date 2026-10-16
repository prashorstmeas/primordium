"""Write golden files for parity tests into game/tests/golden/ (ARCHITECTURE §9).

- rng.json: first 1,000 next_u32() per seed, plus 100 uniform(), 100 irwin_hall() and 100 randint(n).
- floats.json: 1,000 doubles (negatives, subnormals, ±0) as hex and as a base64 array, plus the
  results of + × ÷ sqrt computed in Python, so Godot checks decoding *and* IEEE arithmetic.

Usage: make_golden.py [rng|floats|all]
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

from primordium_sim.rng import Rng
from primordium_sim.state import arr_to_b64, f64_to_hex

ROOT = Path(__file__).resolve().parents[1]
GOLDEN = ROOT / "game" / "tests" / "golden"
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


def main(argv: list[str]) -> int:
    what = argv[0] if argv else "all"
    if what in ("rng", "all"):
        make_rng()
    if what in ("floats", "all"):
        make_floats()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
