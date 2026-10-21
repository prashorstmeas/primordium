"""Vent maps (MILESTONES M11): maps.json, the per-map compiled params, and --map on the CLI."""

import hashlib
import json

import build_params as B  # tools/ is on sys.path via conftest
import numpy as np
import pytest

from primordium_sim import params as P
from primordium_sim.cli import main


def test_shipped_maps():
    maps = P.load_maps()
    assert [m["id"] for m in maps] == ["default", "narrow_vent", "mineral_rich", "restless"]
    assert B.check_maps(maps) is maps
    assert P.map_path("default") == P.default_path()
    with pytest.raises(KeyError):
        P.map_path("atlantis")


def test_compiled_maps_are_current():
    """Every non-default map has a compiled file built from today's params.json and maps.json, and
    there are no leftovers from removed maps. (Rebuilding needs a 20,000-tick warm-up per map, so
    this checks the source hashes, like test_params does for the default.)"""
    params_sha = hashlib.sha256(B.DEFAULT_IN.read_bytes()).hexdigest()
    maps_sha = hashlib.sha256(B.MAPS_IN.read_bytes()).hexdigest()
    ids = [m["id"] for m in P.load_maps()[1:]]
    found = sorted(p.name for p in B.DEFAULT_OUT.parent.glob("params.*.compiled.json"))
    assert found == sorted(f"params.{i}.compiled.json" for i in ids), "run make params"
    for mid in ids:
        doc = json.loads(B.map_out(mid).read_text())
        assert (doc["map"], doc["source_sha256"], doc["maps_sha256"]) == (mid, params_sha, maps_sha), \
            f"params.{mid}.compiled.json is stale; run make params"


def test_maps_change_only_their_keys(default_params):
    for m in P.load_maps()[1:]:
        p = P.load(P.map_path(m["id"]))
        changed = {k for k in p.values if p.values[k] != default_params.values[k]}
        assert changed == set(m["overrides"]), m["id"]
        for k, v in m["overrides"].items():
            assert p.values[k] == v and type(p.values[k]) is type(default_params.values[k])
        world_changed = bool(changed & {"world_seed", "mineral_density"})
        assert np.array_equal(p.minerals, default_params.minerals) != world_changed, m["id"]
        warm_changed = bool(changed - {"flicker_period", "flicker_amp"})
        same_fields = all(np.array_equal(p.fields[f], default_params.fields[f]) for f in P.FIELD_NAMES)
        assert same_fields != warm_changed, m["id"]  # the flicker isn't part of the warm-up


@pytest.mark.parametrize("bad", [
    [{"id": "x", "name": "X", "description": "", "overrides": {}}],                     # no default first
    [{"id": "default", "name": "D", "description": "", "overrides": {"vent_x0": 20}}],  # default overridden
    [{"id": "default", "name": "D", "description": "", "overrides": {}},
     {"id": "x", "name": "X", "description": "", "overrides": {"k_nat": 0.1}}],         # not a map key
    [{"id": "default", "name": "D", "description": "", "overrides": {}},
     {"id": "default", "name": "D", "description": "", "overrides": {}}],               # duplicate id
    [{"id": "default", "name": "D", "description": "", "overrides": {}},
     {"id": "bad id", "name": "X", "description": "", "overrides": {}}],                # not a file-safe id
])
def test_bad_maps_rejected(bad):
    with pytest.raises(B.ParamsError):
        B.check_maps(bad)


def test_bad_map_values_rejected():
    raw = json.loads(B.DEFAULT_IN.read_text())
    m = {"id": "x", "name": "X", "description": "", "overrides": {"vent_x0": 40, "vent_x1": 30}}
    with pytest.raises(B.ParamsError):
        B.compile_map(raw, "", m, "")


def test_cli_map(tmp_path):
    assert main(["run", "--seed", "2", "--ticks", "30", "--map", "narrow_vent",
                 "--out", str(tmp_path / "n")]) == 0
    s = json.loads((tmp_path / "n" / "summary.json").read_text())
    want = hashlib.sha256(P.map_path("narrow_vent").read_bytes()).hexdigest()
    assert (s["map"], s["params_sha256"]) == ("narrow_vent", want)
    assert main(["run", "--seed", "2", "--ticks", "30", "--out", str(tmp_path / "d")]) == 0
    d = json.loads((tmp_path / "d" / "summary.json").read_text())
    assert d["map"] == "default" and d["state_hash"] != s["state_hash"]
    with pytest.raises(SystemExit):
        main(["run", "--seed", "2", "--map", "atlantis", "--out", str(tmp_path / "x")])
    with pytest.raises(SystemExit):
        main(["run", "--seed", "2", "--map", "restless", "--params", str(P.default_path()),
              "--out", str(tmp_path)])
