"""Fields, boundaries, diffusion, reactions, vent schedule (SIM_MODEL §2-4).

Field updates use NumPy, but every array expression is element-wise and keeps the spec's
operation order, so each site gets exactly the scalar result the GDScript port computes.
"""

from collections.abc import Mapping

import numpy as np

FIELD_NAMES = ("H2", "CO2", "ALK", "HEAT", "ORG")
D_KEYS = ("D_h2", "D_co2", "D_alk", "D_heat", "D_org")
H2, CO2, ALK, HEAT, ORG = range(5)


def vent_strength(v: Mapping, t: int) -> float:
    if t < v["stage1_end"]:
        return 1.0
    if t < v["stage2_end"]:
        k = (t - v["stage1_end"]) // (v["flicker_period"] // 2)
        return 1.0 if k % 2 == 0 else 1.0 - v["flicker_amp"]
    x = 1.0 - (t - v["stage2_end"]) / v["wane_ticks"]
    return x if x > 0.0 else 0.0


def stage(v: Mapping, t: int) -> int:
    if t < v["stage1_end"]:
        return 1
    if t < v["stage2_end"]:
        return 2
    return 3


def diffuse(F: np.ndarray, D: float, w: int, h: int) -> np.ndarray:
    """One explicit 5-point step with no-flux edges (§3.1). Returns a new array."""
    G = F.reshape(h, w)
    n = np.empty_like(G)
    s = np.empty_like(G)
    we = np.empty_like(G)
    e = np.empty_like(G)
    n[1:] = G[:-1]
    n[0] = G[0]
    s[:-1] = G[1:]
    s[-1] = G[-1]
    we[:, 1:] = G[:, :-1]
    we[:, 0] = G[:, 0]
    e[:, :-1] = G[:, 1:]
    e[:, -1] = G[:, -1]
    return (G + D * ((((n + s) + we) + e) - 4.0 * G)).reshape(-1)


class World:
    """The five fields plus fixed layout. `F[k]` is field k as a flat f64 array (index y*w + x)."""

    def __init__(self, values: Mapping, minerals: np.ndarray, fields: Mapping[str, np.ndarray]):
        self.v = values
        self.w = w = values["grid_w"]
        self.h = h = values["grid_h"]
        self.n = w * h
        self.D = [float(values[k]) for k in D_KEYS]
        self.F = [np.array(fields[name], dtype=np.float64) for name in FIELD_NAMES]
        self.mineral = np.asarray(minerals, dtype=np.uint8) != 0
        self.top = np.arange(w)
        bottom = (h - 1) * w + np.arange(w)
        is_vent = (np.arange(w) >= values["vent_x0"]) & (np.arange(w) < values["vent_x1"])
        self.vent = bottom[is_vent]
        self.seep = bottom[~is_vent]
        # fixed[k][i]: field k is Dirichlet at site i, so reactions leave it alone (§3.3).
        fixed = [np.zeros(self.n, dtype=bool) for _ in FIELD_NAMES]
        for k in range(5):
            fixed[k][self.top] = True
        fixed[H2][bottom] = True
        fixed[ALK][self.vent] = True
        fixed[HEAT][self.vent] = True
        self.fixed = fixed
        self.react_h2 = self.mineral & ~fixed[H2]
        self.react_co2 = self.mineral & ~fixed[CO2]
        self.react_org = self.mineral & ~fixed[ORG]
        self.zones: list[list[int]] = []  # [x, y, until] in creation order

    def apply_boundaries(self, vs: float) -> None:
        v = self.v
        F = self.F
        F[H2][self.top] = 0.0
        F[CO2][self.top] = v["co2_ocean"]
        F[ALK][self.top] = 0.0
        F[HEAT][self.top] = 0.0
        F[ORG][self.top] = 0.0
        F[H2][self.vent] = v["h2_seep"] + (v["h2_vent"] - v["h2_seep"]) * vs
        F[ALK][self.vent] = v["alk_vent"] * vs
        F[HEAT][self.vent] = v["heat_vent"] * vs
        F[H2][self.seep] = v["h2_seep"]

    def diffuse_all(self) -> None:
        for k in range(5):
            self.F[k] = diffuse(self.F[k], self.D[k], self.w, self.h)

    def zone_sites(self, x: int, y: int) -> np.ndarray:
        """Site indices within stress_radius of (x, y), ascending."""
        r = self.v["stress_radius"]
        out = [yy * self.w + xx
               for yy in range(max(0, y - r), min(self.h, y + r + 1))
               for xx in range(max(0, x - r), min(self.w, x + r + 1))
               if (xx - x) * (xx - x) + (yy - y) * (yy - y) <= r * r]
        return np.array(out, dtype=np.int64)

    def reactions(self, t: int) -> None:
        """§3.3 at every site where the field is not Dirichlet."""
        v = self.v
        F = self.F
        h2, co2 = F[H2], F[CO2]
        sub = np.where(co2 < h2, co2, h2)  # min(H2, CO2) with Python's tie rule
        a = v["k_abio"] * sub
        F[H2] = np.where(self.react_h2, h2 - a, h2)
        F[CO2] = np.where(self.react_co2, co2 - a, co2)
        F[ORG] = np.where(self.react_org, F[ORG] + a, F[ORG])
        F[ALK] = np.where(self.fixed[ALK], F[ALK], F[ALK] - v["alk_decay"] * F[ALK])
        F[HEAT] = np.where(self.fixed[HEAT], F[HEAT], F[HEAT] - v["heat_loss"] * F[HEAT])
        F[ORG] = np.where(self.fixed[ORG], F[ORG], F[ORG] - v["org_decay"] * F[ORG])
        self.zones = [z for z in self.zones if z[2] > t]
        cap = v["heat_cap"]
        for x, y, _until in self.zones:
            idx = self.zone_sites(x, y)
            idx = idx[~self.fixed[HEAT][idx]]
            hv = F[HEAT][idx] + v["stress_heat_rate"]
            F[HEAT][idx] = np.where(hv < cap, hv, cap)  # min(heat_cap, HEAT + rate)

    def step_fields(self, t: int) -> float:
        """Tick steps 2-5 (§6). Returns the vent strength used."""
        vs = vent_strength(self.v, t)
        self.apply_boundaries(vs)
        self.diffuse_all()
        self.apply_boundaries(vs)
        self.reactions(t)
        return vs


def warmup(values: Mapping, minerals: np.ndarray) -> dict[str, np.ndarray]:
    """Fields-only warm-up for build_params (§2): stage-1 vent, no cells, no stress zones."""
    n = values["grid_w"] * values["grid_h"]
    zero = {name: np.zeros(n, dtype=np.float64) for name in FIELD_NAMES}
    world = World(values, minerals, zero)
    for _ in range(values["warmup_ticks"]):
        world.step_fields(0)
    return {name: world.F[k] for k, name in enumerate(FIELD_NAMES)}
