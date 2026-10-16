"""Canonical state bytes, state_hash and JSON dump (ARCHITECTURE §4.3), plus float codecs (§4.2)."""

import base64
import hashlib
import struct

import numpy as np


def f64_to_hex(x: float) -> str:
    return struct.pack("<d", x).hex()


def hex_to_f64(s: str) -> float:
    return struct.unpack("<d", bytes.fromhex(s))[0]


def arr_to_b64(a) -> str:
    return base64.b64encode(np.asarray(a, "<f8").tobytes()).decode("ascii")


def b64_to_arr(s: str) -> np.ndarray:
    return np.frombuffer(base64.b64decode(s), dtype="<f8").astype(np.float64)


def state_bytes(sim) -> bytes:
    """Canonical little-endian state bytes (ARCHITECTURE §4.3)."""
    from .cells import FLOAT_COLS, INT_COLS
    from .events import COOLDOWN_TYPES

    c = sim.cells
    n = len(c)
    parts = [struct.pack("<q", sim.tick)]
    parts += [np.asarray(F, "<f8").tobytes() for F in sim.world.F]
    parts.append(struct.pack("<q", n))
    ints = [getattr(c, col) for col in INT_COLS]
    floats = [getattr(c, col) for col in FLOAT_COLS]
    cell_fmt = "<8q8d"
    for k in range(n):
        parts.append(struct.pack(cell_fmt, *(col[k] for col in ints), *(col[k] for col in floats)))
    parts.append(struct.pack("<4I", *sim.rng.get_state()))
    parts.append(struct.pack("<6q", sim.next_cell_id, sim.phylo.next_id, len(sim.phylo.names),
                             sim.streak_start, sim.err_cat_count, sim.outcome))
    parts.append(struct.pack("<3q", *(sim.cooldown_ready[k] for k in COOLDOWN_TYPES)))
    zones = sim.world.zones
    parts.append(struct.pack("<q", len(zones)))
    for z in zones:
        parts.append(struct.pack("<3q", *z))
    return b"".join(parts)


def state_hash(sim) -> str:
    return hashlib.sha256(state_bytes(sim)).hexdigest()


def dump_state(sim) -> dict:
    """Everything in state_bytes as JSON, floats hex/base64 encoded (§4.2), for diff_state.py."""
    from .cells import FLOAT_COLS, INT_COLS
    from .events import COOLDOWN_TYPES
    from .world import FIELD_NAMES

    c = sim.cells
    return {
        "format": 1,
        "tick": sim.tick,
        "fields": {name: arr_to_b64(sim.world.F[k]) for k, name in enumerate(FIELD_NAMES)},
        "cells": {**{col: list(getattr(c, col)) for col in INT_COLS},
                  **{col: arr_to_b64(getattr(c, col)) for col in FLOAT_COLS}},
        "rng": sim.rng.get_state(),
        "next_cell_id": sim.next_cell_id,
        "next_node_id": sim.phylo.next_id,
        "named_count": len(sim.phylo.names),
        "streak_start": sim.streak_start,
        "err_cat_count": sim.err_cat_count,
        "outcome": sim.outcome,
        "cooldown_ready": [sim.cooldown_ready[k] for k in COOLDOWN_TYPES],
        "zones": [list(z) for z in sim.world.zones],
        "state_hash": state_hash(sim),
    }
