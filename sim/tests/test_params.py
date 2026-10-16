import hashlib
import json
import sys
from pathlib import Path

import pytest

from primordium_sim import params as P

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import build_params as B  # noqa: E402

SRC = ROOT / "game" / "data" / "params.json"
COMPILED = ROOT / "game" / "data" / "params.compiled.json"


def test_compiled_matches_source():
    doc = json.loads(COMPILED.read_text())
    assert doc["source_sha256"] == hashlib.sha256(SRC.read_bytes()).hexdigest(), \
        "params.compiled.json is stale; run make params"


def test_every_schema_key_present_and_typed():
    p = P.load(COMPILED)
    assert set(p.values) == set(B.ALL_KEYS)
    for k in B.ALL_KEYS:
        assert isinstance(getattr(p, k), int if k in B.INT_KEYS else float), k
    n = p.grid_w * p.grid_h
    assert p.minerals.shape == (n,)
    assert all(p.fields[f].shape == (n,) for f in P.FIELD_NAMES)


@pytest.mark.parametrize("key,val", [("D_alk", 0.25), ("L_max", 63), ("vent_x1", 65), ("grid_w", 1.5),
                                     ("flicker_period", 1), ("wane_ticks", 0)])
def test_validation_rejects(key, val):
    raw = json.loads(SRC.read_text())
    flat = B.flatten(raw)
    flat[key] = val
    with pytest.raises(B.ParamsError):
        B.validate(flat)


def test_unknown_and_missing_keys_rejected():
    raw = json.loads(SRC.read_text())
    raw["energy"]["bogus"] = 1.0
    with pytest.raises(B.ParamsError):
        B.flatten(raw)
    raw = json.loads(SRC.read_text())
    del raw["cells"]["n_init"]
    with pytest.raises(B.ParamsError):
        B.flatten(raw)
