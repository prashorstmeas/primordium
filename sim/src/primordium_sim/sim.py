"""Sim: new(seed), step(), queue_event(), outcome (ARCHITECTURE §2, SIM_MODEL §6)."""

from types import SimpleNamespace

from . import events, stats
from .cells import Cells
from .metabolism import energy_delta, site_score
from .mutation import clamp01, mutate_child, mutation_rate
from .params import Params
from .phylogeny import ROOT, Phylogeny
from .rng import Rng
from .state import dump_state, state_bytes, state_hash
from .world import ALK, CO2, H2, HEAT, ORG, World

# Neighbour order for movement (§11): N, E, S, W.
MOVE_DIRS = ((0, -1), (1, 0), (0, 1), (-1, 0))


class Sim:
    def __init__(self, params: Params, seed: int):
        self.params = params
        self.seed = seed
        self.K = K = SimpleNamespace(**params.values, values=params.values)
        self.world = World(params.values, params.minerals, params.fields)
        self.rng = Rng(seed)
        self.cells = Cells()
        self.phylo = Phylogeny()
        self.tick = 0
        self.next_cell_id = 0
        self.outcome = stats.RUNNING
        self.luca_node = -1
        self.streak_start = -1
        self.err_cat_count = 0
        self.cooldown_ready = dict.fromkeys(events.COOLDOWN_TYPES, 0)
        self.births_since_check = 0
        self.deaths_since_check = 0
        self.stats_history: list[dict] = []
        self._scheduled: dict[int, list[dict]] = {}
        self.event_log: list[dict] = []  # every applied or rejected event, with its result
        self._seed_population(K)

    # --- setup -------------------------------------------------------------------------

    def s_abs(self, s: float) -> float:
        return self.K.s_min + (self.K.s_max - self.K.s_min) * s

    def _seed_population(self, K) -> None:
        """§5.1: one randint per cell for the site, then Irwin-Hall jitter for p q h r s m."""
        alk = self.world.F[ALK]
        candidates = [i for i in range(self.world.n)
                      if (4.0 * float(alk[i])) * (1.0 - float(alk[i])) >= K.seed_gnat_min]
        if not candidates:
            raise ValueError("no site has G_nat >= seed_gnat_min; check params and warm-up")
        init = (K.init_p, K.init_q, K.init_h, K.init_r, K.init_s, K.init_m)
        full = (1 << K.L_init) - 1
        for _ in range(K.n_init):
            site = candidates[self.rng.randint(len(candidates))]
            tr = tuple(clamp01(init[j] + K.sigma_init * self.rng.irwin_hall()) for j in range(6))
            node = self.phylo.new_node(ROOT, 0, 0, tr, K.L_init, K.L_init)
            self.cells.append((self.next_cell_id, node, site % K.grid_w, site // K.grid_w, K.L_init,
                               full, 0, -1, K.e_reserve * 0.5, self.s_abs(tr[4]) * 0.5, *tr))
            self.next_cell_id += 1

    # --- events ------------------------------------------------------------------------

    def queue_event(self, evt: dict) -> None:
        """Schedule evt for the next tick to execute (evt["t"] = sim.tick)."""
        evt = dict(evt, t=self.tick)
        self.schedule_event(evt)

    def schedule_event(self, evt: dict) -> None:
        """Schedule evt at its own "t" (used when replaying a saved log)."""
        self._scheduled.setdefault(int(evt["t"]), []).append(evt)

    def cell_positions(self) -> dict[int, int]:
        return {cid: k for k, cid in enumerate(self.cells.cell_id)}

    def _apply_events(self) -> None:
        for evt in self._scheduled.pop(self.tick, []):
            ok, reason = events.apply_event(self, evt)
            self.event_log.append({**evt, "accepted": ok, "reason": reason})

    # --- tick --------------------------------------------------------------------------

    def step(self) -> None:
        """Advance exactly one tick (§6). Does nothing once the run has ended."""
        if self.outcome != stats.RUNNING:
            return
        K = self.K
        t = self.tick
        world = self.world
        rng = self.rng
        uniform = rng.uniform

        self._apply_events()                                    # 1
        world.step_fields(t)                                    # 2-5

        c = self.cells
        n = len(c)
        w, h = K.grid_w, K.grid_h
        occ = [0] * world.n                                     # 6
        for k in range(n):
            occ[c.y[k] * w + c.x[k]] += 1

        perm = list(range(n))                                   # 7
        for i in range(n - 1, 0, -1):
            j = rng.randint(i + 1)
            perm[i], perm[j] = perm[j], perm[i]

        # Scalar phase works on Python lists; consumed fields are written back afterwards.
        F = world.F
        H2l, CO2l, ALKl, HEATl, ORGl = (F[k].tolist() for k in (H2, CO2, ALK, HEAT, ORG))
        cx, cy, cL, cloci, cgen, cshel = c.x, c.y, c.L, c.loci, c.gen, c.shelter_until
        cE, cM, cp, cq, ch, cr, cs, cm = c.energy, c.mass, c.p, c.q, c.h, c.r, c.s, c.m
        dead = [False] * n
        n_dead = 0
        births: list[tuple] = []

        for k in perm:                                          # 8
            u_move = uniform()
            u_death = uniform()
            p, q, hh, m = cp[k], cq[k], ch[k], cm[k]
            x, y = cx[k], cy[k]
            site = y * w + x

            # move
            if u_move < K.move_prob * m:
                best = site_score(K, p, q, hh, ALKl[site], H2l[site], CO2l[site], ORGl[site],
                                  HEATl[site])
                bx, by = x, y
                for dx, dy in MOVE_DIRS:
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h:
                        ns = ny * w + nx
                        sc = site_score(K, p, q, hh, ALKl[ns], H2l[ns], CO2l[ns], ORGl[ns], HEATl[ns])
                        if sc > best:
                            best, bx, by = sc, nx, ny
                if bx != x or by != y:
                    occ[site] -= 1
                    x, y = bx, by
                    site = y * w + x
                    occ[site] += 1
                    cx[k], cy[k] = x, y

            # metabolise
            sheltered = t < cshel[k]
            L = cL[k]
            loci = cloci[k]
            mass = cM[k]
            energy = cE[k] + energy_delta(K, site, p, q, hh, m, L, loci.bit_count(), mass, sheltered,
                                          H2l, CO2l, ALKl, HEATl, ORGl)

            # grow
            if energy > K.e_reserve:
                mass = mass + (energy - K.e_reserve) * K.growth_eff
                energy = K.e_reserve
            if energy < 0.0:
                mass = mass + energy
                energy = 0.0
            cE[k] = energy
            cM[k] = mass

            # die?
            is_dead = mass < K.m_min
            if not is_dead:
                d = K.d0 + K.d_crowd * max(0, occ[site] - K.k_per_site)
                if sheltered:
                    d = d * K.shelter_mortality_mult
                is_dead = u_death < d
            if is_dead:
                dead[k] = True
                n_dead += 1
                occ[site] -= 1
                continue

            # divide?
            r = cr[k]
            div_cost = K.div_cost_base + K.div_cost_fidelity * r
            if not (mass >= self.s_abs(cs[k]) and energy >= div_cost
                    and (n - n_dead) + len(births) < K.n_max):
                continue
            energy = (energy - div_cost) * 0.5
            mass = mass * 0.5
            cE[k] = energy
            cM[k] = mass
            gen = cgen[k] + 1
            cgen[k] = gen
            old = c.node[k]
            parent_traits = (p, q, hh, r, cs[k], m)
            c.node[k] = self.phylo.new_node(old, t, gen, parent_traits, L, loci.bit_count())
            child_id = self.next_cell_id
            self.next_cell_id += 1
            child_traits = list(parent_traits)
            cL2, cloci2 = mutate_child(K, rng, mutation_rate(K, r), L, loci, child_traits)
            n_func2 = cloci2.bit_count()
            child_node = self.phylo.new_node(old, t, gen, tuple(child_traits), cL2, n_func2)
            if n_func2 / cL2 < K.functional_min_frac:
                continue  # non-viable: discarded; its node is pruned later
            births.append((child_id, child_node, x, y, cL2, cloci2, gen, -1, energy, mass,
                           *child_traits))
            occ[site] += 1

        F[H2][:] = H2l                                          # write back consumed fields
        F[CO2][:] = CO2l
        F[ORG][:] = ORGl

        c.compact(dead)                                         # 9
        for row in births:
            c.append(row)
        self.births_since_check += len(births)
        self.deaths_since_check += n_dead

        self.tick = t + 1                                       # 10
        if self.tick % K.check_interval == 0 or len(c) == 0 or self.tick >= K.max_ticks:
            stats.check(self)
        if self.tick % K.prune_interval == 0:                   # 11
            self.phylo.prune(c.node)

    def run(self, ticks: int | None = None) -> None:
        end = self.K.max_ticks if ticks is None else self.tick + ticks
        while self.outcome == stats.RUNNING and self.tick < end:
            self.step()

    # --- outputs -----------------------------------------------------------------------

    @property
    def outcome_name(self) -> str:
        return stats.OUTCOME_NAMES[self.outcome]

    def state_bytes(self) -> bytes:
        return state_bytes(self)

    def state_hash(self) -> str:
        return state_hash(self)

    def dump_state(self) -> dict:
        return dump_state(self)

    def export_newick(self) -> str:
        self.phylo.prune(self.cells.node)
        return self.phylo.newick(dict(zip(self.cells.node, self.cells.cell_id, strict=True)))
