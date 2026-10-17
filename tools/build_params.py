"""params.json -> params.compiled.json (ARCHITECTURE §5).

Validates keys and types, builds mineral sites with the world RNG, runs the fields-only
warm-up, and writes the compiled file that both implementations load.

Also compiles game/data/mutators.json -> mutators.compiled.json (MVP_SPEC §12.3): each mutator's
overrides are validated against the schema, may not touch warm-up keys (world, fields), and floats
are hex-encoded like params so no decimal text crosses between languages.

Usage: build_params.py [--in game/data/params.json] [--out game/data/params.compiled.json]
                       [--set key=value ...]
"""

import argparse
import base64
import hashlib
import json
import sys
from pathlib import Path

import numpy as np

from primordium_sim import world
from primordium_sim.params import FIELD_NAMES, FORMAT
from primordium_sim.rng import Rng
from primordium_sim.state import arr_to_b64, f64_to_hex

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_IN = ROOT / "game" / "data" / "params.json"
DEFAULT_OUT = ROOT / "game" / "data" / "params.compiled.json"
MUTATORS_IN = ROOT / "game" / "data" / "mutators.json"
MUTATORS_OUT = ROOT / "game" / "data" / "mutators.compiled.json"
EVENT_TYPES = ("SHELTER", "RELOCATE", "STRESS", "NAME_CLADE")

# Schema: every key, grouped as in SIM_MODEL §15. Keys in INT_KEYS are ints; everything else is float.
GROUPS: dict[str, tuple[str, ...]] = {
    "world": ("grid_w", "grid_h", "vent_x0", "vent_x1", "world_seed", "mineral_density", "warmup_ticks"),
    "fields": ("D_h2", "D_co2", "D_alk", "D_heat", "D_org", "h2_vent", "h2_seep", "co2_ocean",
               "alk_vent", "heat_vent", "alk_decay", "heat_loss", "org_decay", "k_abio", "heat_cap"),
    "schedule": ("stage1_end", "stage2_end", "flicker_period", "flicker_amp", "wane_ticks", "max_ticks"),
    "cells": ("n_init", "n_max", "k_per_site", "seed_gnat_min", "init_p", "init_q", "init_h", "init_r",
              "init_s", "init_m", "sigma_init", "L_init", "L_min", "L_max", "s_min", "s_max"),
    "energy": ("k_nat", "k_pump", "k_org", "km_sub", "km_org", "c_sub", "beta_locus", "c_base", "c_leak",
               "c_pump", "c_heat", "c_locus", "c_move", "e_reserve", "growth_eff", "div_cost_base",
               "div_cost_fidelity", "m_min", "d0", "d_crowd", "move_prob"),
    "mutation": ("mu_max", "mu_min", "back_mut_frac", "len_mut_scale", "trait_mut_scale", "sigma_trait",
                 "functional_min_frac"),
    "checks": ("check_interval", "prune_interval", "min_pop", "max_p", "min_q", "min_L", "min_func_frac",
               "luca_generations", "err_cat_frac", "err_cat_checks"),
    "player": ("shelter_cooldown", "shelter_duration", "shelter_mortality_mult", "shelter_cost_mult",
               "relocate_cooldown", "relocate_max", "stress_cooldown", "stress_duration", "stress_radius",
               "stress_heat_rate", "max_named_clades"),
}
INT_KEYS = frozenset({
    "grid_w", "grid_h", "vent_x0", "vent_x1", "world_seed", "warmup_ticks",
    "stage1_end", "stage2_end", "flicker_period", "wane_ticks", "max_ticks",
    "n_init", "n_max", "k_per_site", "L_init", "L_min", "L_max",
    "check_interval", "prune_interval", "min_pop", "min_L", "luca_generations", "err_cat_checks",
    "shelter_cooldown", "shelter_duration", "relocate_cooldown", "relocate_max",
    "stress_cooldown", "stress_duration", "stress_radius", "max_named_clades",
})
ALL_KEYS = tuple(k for keys in GROUPS.values() for k in keys)
D_KEYS = ("D_h2", "D_co2", "D_alk", "D_heat", "D_org")


class ParamsError(ValueError):
    pass


def flatten(raw: dict) -> dict[str, int | float]:
    if set(raw) != set(GROUPS):
        raise ParamsError(f"groups must be exactly {list(GROUPS)}; got {list(raw)}")
    flat: dict[str, int | float] = {}
    for group, keys in GROUPS.items():
        got = raw[group]
        missing = [k for k in keys if k not in got]
        extra = [k for k in got if k not in keys]
        if missing or extra:
            raise ParamsError(f"group {group!r}: missing {missing}, unknown {extra}")
        flat.update(got)
    return flat


def validate(flat: dict[str, int | float]) -> dict[str, int | float]:
    out: dict[str, int | float] = {}
    for k in ALL_KEYS:
        v = flat[k]
        if isinstance(v, bool) or not isinstance(v, int | float):
            raise ParamsError(f"{k} must be a number, got {v!r}")
        if k in INT_KEYS:
            if not isinstance(v, int):
                raise ParamsError(f"{k} must be an integer, got {v!r}")
            out[k] = int(v)
        else:
            out[k] = float(v)
    for k in D_KEYS:
        if not out[k] <= 0.24:
            raise ParamsError(f"{k} = {out[k]} exceeds the stability limit 0.24")
    if not out["vent_x0"] < out["vent_x1"] <= out["grid_w"]:
        raise ParamsError("need vent_x0 < vent_x1 <= grid_w")
    if not out["L_max"] <= 62:
        raise ParamsError("L_max must be <= 62 (loci bitmask uses bits 0-61)")
    if out["vent_x0"] < 0 or out["grid_w"] < 1 or out["grid_h"] < 2:
        raise ParamsError("bad grid dimensions")
    if not out["L_min"] <= out["L_init"] <= out["L_max"]:
        raise ParamsError("need L_min <= L_init <= L_max")
    if out["flicker_period"] < 2:
        raise ParamsError("flicker_period must be >= 2 (stage 2 uses flicker_period // 2)")
    for k in ("wane_ticks", "check_interval", "prune_interval"):
        if out[k] < 1:
            raise ParamsError(f"{k} must be >= 1")
    return out


def build_minerals(v: dict[str, int | float]) -> np.ndarray:
    rng = Rng(v["world_seed"])
    n = v["grid_w"] * v["grid_h"]
    out = np.zeros(n, dtype=np.uint8)
    for i in range(n):
        if rng.uniform() < v["mineral_density"]:
            out[i] = 1
    return out


def compile_params(raw: dict, source_sha256: str, overrides: dict | None = None) -> dict:
    flat = flatten(raw)
    for k, val in (overrides or {}).items():
        if k not in flat:
            raise ParamsError(f"unknown override key {k!r}")
        flat[k] = val
    v = validate(flat)
    minerals = build_minerals(v)
    fields = world.warmup(v, minerals)
    return {
        "format": FORMAT,
        "source_sha256": source_sha256,
        "ints": {k: v[k] for k in ALL_KEYS if k in INT_KEYS},
        "floats": {k: f64_to_hex(v[k]) for k in ALL_KEYS if k not in INT_KEYS},
        "minerals": base64.b64encode(minerals.tobytes()).decode("ascii"),
        "fields": {name: arr_to_b64(fields[name]) for name in FIELD_NAMES},
    }


def write_compiled(doc: dict, out: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, indent=1) + "\n")


def compile_mutators(raw: dict, source_sha256: str) -> dict:
    """Validate mutator presets and encode their overrides like compiled params."""
    warmup_keys = set(GROUPS["world"]) | set(GROUPS["fields"])
    out = []
    for mid, m in raw.items():
        if not isinstance(m, dict) or not isinstance(m.get("name"), str):
            raise ParamsError(f"mutator {mid!r}: needs a name")
        ints: dict[str, int] = {}
        floats: dict[str, str] = {}
        for k, val in m.get("overrides", {}).items():
            if k not in ALL_KEYS:
                raise ParamsError(f"mutator {mid!r}: unknown key {k!r}")
            if k in warmup_keys:
                raise ParamsError(f"mutator {mid!r}: {k!r} affects the warm-up; not allowed")
            if k in INT_KEYS:
                if isinstance(val, bool) or not isinstance(val, int):
                    raise ParamsError(f"mutator {mid!r}: {k!r} must be an int")
                ints[k] = val
            else:
                if isinstance(val, bool) or not isinstance(val, (int, float)):
                    raise ParamsError(f"mutator {mid!r}: {k!r} must be a number")
                floats[k] = f64_to_hex(float(val))
        disable = list(m.get("disable", []))
        for e in disable:
            if e not in EVENT_TYPES:
                raise ParamsError(f"mutator {mid!r}: unknown event type {e!r} in disable")
        out.append({"id": mid, "name": m["name"], "description": m.get("description", ""),
                    "ints": ints, "floats": floats, "disable": disable})
    return {"format": FORMAT, "source_sha256": source_sha256, "mutators": out}


def parse_set(items: list[str]) -> dict[str, int | float]:
    res: dict[str, int | float] = {}
    for item in items:
        k, _, val = item.partition("=")
        res[k] = int(val) if k in INT_KEYS else float(val)
    return res


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--in", dest="src", type=Path, default=DEFAULT_IN)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--set", nargs="*", default=[], help="override key=value (not for the shipped file)")
    args = ap.parse_args(argv)
    raw_bytes = args.src.read_bytes()
    try:
        doc = compile_params(json.loads(raw_bytes), hashlib.sha256(raw_bytes).hexdigest(),
                             parse_set(args.set))
    except ParamsError as e:
        print(f"build_params: {e}", file=sys.stderr)
        return 1
    write_compiled(doc, args.out)
    print(f"build_params: wrote {args.out}")
    if args.src == DEFAULT_IN and MUTATORS_IN.exists():
        mraw = MUTATORS_IN.read_bytes()
        try:
            mdoc = compile_mutators(json.loads(mraw), hashlib.sha256(mraw).hexdigest())
        except ParamsError as e:
            print(f"build_params: {e}", file=sys.stderr)
            return 1
        write_compiled(mdoc, MUTATORS_OUT)
        print(f"build_params: wrote {MUTATORS_OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
