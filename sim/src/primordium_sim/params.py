"""Load params.compiled.json into a frozen dataclass (ARCHITECTURE §5)."""

import base64
import hashlib
import json
from collections.abc import Mapping
from dataclasses import dataclass, field, replace
from pathlib import Path

import numpy as np

from .state import b64_to_arr, hex_to_f64

FIELD_NAMES = ("H2", "CO2", "ALK", "HEAT", "ORG")
FORMAT = 1


@dataclass(frozen=True)
class Params:
    values: Mapping[str, int | float]
    minerals: np.ndarray  # u8 per site
    fields: Mapping[str, np.ndarray]  # warmed-up initial fields, f64 per site
    source_sha256: str = ""
    compiled_sha256: str = ""
    int_keys: frozenset[str] = field(default_factory=frozenset)

    def __getattr__(self, name: str):
        values = object.__getattribute__(self, "values")
        if name in values:
            return values[name]
        raise AttributeError(name)

    def with_values(self, **overrides) -> "Params":
        """Overrides that don't affect world build (minerals, warm-up), e.g. trait or rate controls."""
        for k in overrides:
            if k not in self.values:
                raise KeyError(k)
        return replace(self, values={**self.values, **overrides})


def from_compiled(doc: dict, compiled_sha256: str = "") -> Params:
    if doc.get("format") != FORMAT:
        raise ValueError(f"unsupported compiled params format {doc.get('format')}")
    values: dict[str, int | float] = {k: int(v) for k, v in doc["ints"].items()}
    values.update({k: hex_to_f64(v) for k, v in doc["floats"].items()})
    minerals = np.frombuffer(base64.b64decode(doc["minerals"]), dtype=np.uint8).copy()
    fields = {name: b64_to_arr(doc["fields"][name]) for name in FIELD_NAMES}
    return Params(values, minerals, fields, doc.get("source_sha256", ""), compiled_sha256,
                  frozenset(doc["ints"]))


def load(path: str | Path) -> Params:
    raw = Path(path).read_bytes()
    return from_compiled(json.loads(raw), hashlib.sha256(raw).hexdigest())


def default_path() -> Path:
    return Path(__file__).resolve().parents[3] / "game" / "data" / "params.compiled.json"


DEFAULT_MAP = "default"


def maps_path() -> Path:
    return default_path().with_name("maps.json")


def load_maps(path: str | Path | None = None) -> list[dict]:
    """Vent maps (MILESTONES M11): [{id, name, description, overrides}], `default` first."""
    return json.loads(Path(path or maps_path()).read_text())


def map_path(map_id: str) -> Path:
    """Compiled params for a map: params.compiled.json for the default, else params.<id>.compiled.json."""
    if map_id == DEFAULT_MAP:
        return default_path()
    if map_id not in {m["id"] for m in load_maps()}:
        raise KeyError(f"unknown map {map_id!r}")
    return default_path().with_name(f"params.{map_id}.compiled.json")


def mutators_path() -> Path:
    return default_path().with_name("mutators.compiled.json")


def load_mutators(path: str | Path | None = None) -> dict[str, dict]:
    """Compiled mutator presets (MVP_SPEC §12.3): id -> {name, overrides, disable}, in file order."""
    doc = json.loads(Path(path or mutators_path()).read_text())
    if doc.get("format") != FORMAT:
        raise ValueError(f"unsupported compiled mutators format {doc.get('format')}")
    out: dict[str, dict] = {}
    for m in doc["mutators"]:
        over: dict[str, int | float] = {k: int(v) for k, v in m["ints"].items()}
        over.update({k: hex_to_f64(v) for k, v in m["floats"].items()})
        out[m["id"]] = {"name": m["name"], "overrides": over, "disable": list(m["disable"])}
    return out


def mutator_overrides(ids: list[str], path: str | Path | None = None) -> dict[str, int | float]:
    """Merged overrides for the chosen mutators, applied in the given order."""
    table = load_mutators(path)
    over: dict[str, int | float] = {}
    for mid in ids:
        if mid not in table:
            raise KeyError(f"unknown mutator {mid!r}")
        over.update(table[mid]["overrides"])
    return over
