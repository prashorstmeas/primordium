import json
import sys
from pathlib import Path

import pytest

from primordium_sim import params as P

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import build_params as B  # noqa: E402

# Small world in the spirit of the M4 golden world (ARCHITECTURE §9), with a short warm-up.
SMALL = {"grid_w": 16, "grid_h": 16, "vent_x0": 6, "vent_x1": 10, "n_init": 30, "stage1_end": 100,
         "stage2_end": 200, "wane_ticks": 100, "max_ticks": 400, "warmup_ticks": 2000}


@pytest.fixture(scope="session")
def small_params() -> P.Params:
    raw = json.loads((ROOT / "game" / "data" / "params.json").read_text())
    return P.from_compiled(B.compile_params(raw, "test-small", SMALL))


@pytest.fixture(scope="session")
def default_params() -> P.Params:
    return P.load(P.default_path())
