import hashlib
import json

import build_params as B  # tools/ is on sys.path via conftest
import pytest

from primordium_sim import params as P


def test_shipped_mutators_load_and_differ_from_defaults(default_params):
    table = P.load_mutators()
    assert list(table) == ["fast_collapse", "sloppy_copiers", "crowded_vent", "lean_times", "no_shelter"]
    for m in table.values():
        for k, v in m["overrides"].items():
            assert v != default_params.values[k]
    assert table["no_shelter"]["disable"] == ["SHELTER"]
    assert P.mutator_overrides(["fast_collapse", "lean_times"]) == {"wane_ticks": 800, "beta_locus": 0.15}


def test_compiled_mutators_are_current():
    src = B.MUTATORS_IN.read_bytes()
    doc = B.compile_mutators(json.loads(src), hashlib.sha256(src).hexdigest())
    assert doc == json.loads(B.MUTATORS_OUT.read_text()), "run make params"


@pytest.mark.parametrize("bad", [
    {"x": {"name": "X", "overrides": {"alk_decay": 0.1}}},      # warm-up key
    {"x": {"name": "X", "overrides": {"nope": 1}}},              # unknown key
    {"x": {"name": "X", "overrides": {"wane_ticks": 1.5}}},      # int key as float
    {"x": {"name": "X", "overrides": {}, "disable": ["FLY"]}},   # unknown event type
])
def test_bad_mutators_rejected(bad):
    with pytest.raises(B.ParamsError):
        B.compile_mutators(bad, "")
