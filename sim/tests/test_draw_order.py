"""Hand-derived 2-cell, 3-tick scenario: the draw sequence of SIM_MODEL §7, replayed independently.

Cell A starts big enough to divide on tick 0; cell B can't divide. Nobody moves (m = 0) or dies
(d0 = d_crowd = 0), so every draw is accounted for by the permutation, u_move/u_death and the
child's mutation draws. A mirror RNG follows the spec by hand and must end in the same state
and produce the same child.
"""

from primordium_sim.cells import COLS, Cells
from primordium_sim.mutation import clamp01
from primordium_sim.rng import Rng
from primordium_sim.sim import Sim

SEED = 99


def _setup(small_params) -> Sim:
    p = small_params.with_values(d0=0.0, d_crowd=0.0)
    sim = Sim(p, 1)
    c = Cells()
    #         id node  x  y  L  loci    gen shel  energy mass p    q    h    r    s    m
    c.append((0, 1, 7, 14, 4, 0b1111, 0, -1, 1.0, 6.0, 0.5, 0.5, 0.5, 0.0, 1.0, 0.0))
    c.append((1, 2, 3, 10, 4, 0b1111, 0, -1, 0.5, 1.0, 0.5, 0.5, 0.5, 0.0, 1.0, 0.0))
    sim.cells = c
    sim.next_cell_id = 2
    sim.rng = Rng(SEED)
    return sim


def _expected_child(K, r: Rng) -> tuple[int, int, list[float]]:
    """Spec §10 mutation for A's child, drawing from the mirror RNG."""
    mu = K.mu_max  # r = 0
    L, loci = 4, 0b1111
    for i in range(4):
        u = r.uniform()
        if (loci >> i) & 1 and u < mu:
            loci &= ~(1 << i)
        elif not (loci >> i) & 1 and u < mu * K.back_mut_frac:
            loci |= 1 << i
    if r.uniform() < min(1.0, mu * K.len_mut_scale):
        u2 = r.uniform()
        if u2 < 0.5 and L < K.L_max:
            j = r.randint(L)
            loci |= ((loci >> j) & 1) << L
            L += 1
        elif L > K.L_min:
            loci &= ~(1 << (L - 1))
            L -= 1
    traits = [0.5, 0.5, 0.5, 0.0, 1.0, 0.0]
    for k in range(6):
        if r.uniform() < min(1.0, mu * K.trait_mut_scale):
            traits[k] = clamp01(traits[k] + K.sigma_trait * r.irwin_hall())
    return L, loci, traits


def _perm(r: Rng, n: int) -> list[int]:
    perm = list(range(n))
    for i in range(n - 1, 0, -1):
        j = r.randint(i + 1)
        perm[i], perm[j] = perm[j], perm[i]
    return perm


def test_two_cells_three_ticks(small_params):
    sim = _setup(small_params)
    K = sim.K
    node0 = sim.phylo.next_id
    mirror = Rng(SEED)

    # tick 0: permutation of [A, B], then u_move, u_death per cell; A divides right after its own two.
    child = None
    for k in _perm(mirror, 2):
        mirror.uniform()
        mirror.uniform()
        if k == 0:
            child = _expected_child(K, mirror)
    # ticks 1 and 2: three cells (A, B, child), no divisions.
    for _ in range(2):
        _perm(mirror, 3)
        for _k in range(3):
            mirror.uniform()
            mirror.uniform()

    for _ in range(3):
        sim.step()

    assert sim.rng.get_state() == mirror.get_state()
    c = sim.cells
    assert len(c) == 3 and c.cell_id == [0, 1, 2]
    L, loci, traits = child
    row = dict(zip(COLS, c.row(2), strict=True))
    assert (row["L"], row["loci"]) == (L, loci)
    assert [row[t] for t in ("p", "q", "h", "r", "s", "m")] == traits
    assert (row["x"], row["y"], row["gen"], row["shelter_until"]) == (7, 14, 1, -1)
    # parent node is created before the child node, both children of A's old node 1
    assert c.node[0] == node0 and row["node"] == node0 + 1
    assert sim.phylo.parent_of(node0) == 1 and sim.phylo.parent_of(node0 + 1) == 1
    assert c.gen[0] == 1 and c.gen[1] == 0
    # parent and child split the remaining mass equally
    assert c.mass[0] < K.s_min + (K.s_max - K.s_min) * 1.0
