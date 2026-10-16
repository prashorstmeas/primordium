"""Player events, validation and cooldowns (SIM_MODEL §14, ARCHITECTURE §6-7).

Events are dicts as in the save file: {"t", "type", ...payload}. Applying one returns
(accepted, reason). No event consumes RNG draws.
"""

SHELTER, RELOCATE, STRESS, NAME_CLADE = "SHELTER", "RELOCATE", "STRESS", "NAME_CLADE"
EVENT_TYPES = (SHELTER, RELOCATE, STRESS, NAME_CLADE)
COOLDOWN_TYPES = (SHELTER, RELOCATE, STRESS)  # canonical order for state bytes
NAME_MAX_CHARS = 24

# ARCHITECTURE §7: all (dx, dy) with |dx|, |dy| <= 3, sorted by (dx*dx + dy*dy, dy, dx).
RELOCATE_OFFSETS: tuple[tuple[int, int], ...] = tuple(sorted(
    ((dx, dy) for dy in range(-3, 4) for dx in range(-3, 4)),
    key=lambda o: (o[0] * o[0] + o[1] * o[1], o[1], o[0])))


def _int(v) -> int | None:
    if isinstance(v, bool):
        return None
    if isinstance(v, int):
        return v
    if isinstance(v, float) and v.is_integer():
        return int(v)
    return None


def _ids(evt: dict) -> list[int] | None:
    raw = evt.get("cell_ids")
    if not isinstance(raw, list):
        return None
    out = []
    for v in raw:
        i = _int(v)
        if i is None:
            return None
        out.append(i)
    return out


def valid_cells(sim, ids: list[int]) -> list[int]:
    """Living listed cells as list positions, ascending cell_id, without duplicates."""
    pos = sim.cell_positions()
    return [pos[i] for i in sorted(set(ids)) if i in pos]


def apply_event(sim, evt: dict) -> tuple[bool, str]:
    t = sim.tick
    K = sim.K
    kind = evt.get("type")
    if kind not in EVENT_TYPES:
        return False, "unknown type"
    if kind in COOLDOWN_TYPES and t < sim.cooldown_ready[kind]:
        return False, "cooldown"
    cells = sim.cells

    if kind == SHELTER:
        ids = _ids(evt)
        if ids is None:
            return False, "bad payload"
        ks = valid_cells(sim, ids)
        if not ks:
            return False, "no living cells"
        for k in ks:
            cells.shelter_until[k] = t + K.shelter_duration
        sim.cooldown_ready[SHELTER] = t + K.shelter_cooldown
        return True, ""

    if kind == RELOCATE:
        ids = _ids(evt)
        x, y = _int(evt.get("x")), _int(evt.get("y"))
        if ids is None or x is None or y is None:
            return False, "bad payload"
        if len(set(ids)) > K.relocate_max:
            return False, "too many cells"
        if not (0 <= x < K.grid_w and 0 <= y < K.grid_h):
            return False, "target out of bounds"
        ks = valid_cells(sim, ids)
        if not ks:
            return False, "no living cells"
        placed = 0
        o = 0
        for k in ks:
            while o < len(RELOCATE_OFFSETS):
                tx = x + RELOCATE_OFFSETS[o][0]
                ty = y + RELOCATE_OFFSETS[o][1]
                if 0 <= tx < K.grid_w and 0 <= ty < K.grid_h and placed < K.k_per_site:
                    break
                o += 1
                placed = 0
            if o == len(RELOCATE_OFFSETS):
                break  # only near a corner with large k: the rest stay where they are
            cells.x[k] = tx
            cells.y[k] = ty
            placed += 1
        sim.cooldown_ready[RELOCATE] = t + K.relocate_cooldown
        return True, ""

    if kind == STRESS:
        x, y = _int(evt.get("x")), _int(evt.get("y"))
        if x is None or y is None:
            return False, "bad payload"
        sim.world.zones.append([x, y, t + K.stress_duration])
        sim.cooldown_ready[STRESS] = t + K.stress_cooldown
        return True, ""

    # NAME_CLADE
    ids = _ids(evt)
    name = evt.get("name")
    if ids is None or not isinstance(name, str):
        return False, "bad payload"
    if not 1 <= len(name) <= NAME_MAX_CHARS:
        return False, "bad name length"
    if len(sim.phylo.names) >= K.max_named_clades:
        return False, "name cap reached"
    ks = valid_cells(sim, ids)
    if not ks:
        return False, "no living cells"
    node = sim.phylo.mrca([cells.node[k] for k in ks])
    sim.phylo.names[node] = name
    return True, ""
