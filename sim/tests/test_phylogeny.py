import re

import pytest

from primordium_sim.phylogeny import ROOT, Phylogeny
from primordium_sim.sim import Sim

T6 = (0.5,) * 6


def parse_newick(s: str) -> dict:
    """Minimal recursive-descent Newick parser: {"label", "length", "children"}. Raises on bad input."""
    pos = 0

    def node() -> dict:
        nonlocal pos
        children = []
        if s[pos] == "(":
            pos += 1
            children.append(node())
            while s[pos] == ",":
                pos += 1
                children.append(node())
            if s[pos] != ")":
                raise ValueError(f"expected ')' at {pos}")
            pos += 1
        m = re.compile(r"[^:,();]*").match(s, pos)
        label = m.group(0)
        pos = m.end()
        length = None
        if s[pos] == ":":
            m = re.compile(r"-?\d+").match(s, pos + 1)
            length = int(m.group(0))
            pos = m.end()
        return {"label": label, "length": length, "children": children}

    tree = node()
    if s[pos:] != ";":
        raise ValueError(f"trailing text at {pos}: {s[pos:pos + 20]!r}")
    return tree


def leaves(t: dict) -> list[dict]:
    if not t["children"]:
        return [t]
    return [x for ch in t["children"] for x in leaves(ch)]


def all_nodes(t: dict) -> list[dict]:
    return [t] + [x for ch in t["children"] for x in all_nodes(ch)]


@pytest.fixture(scope="module")
def ran_sim(small_params) -> Sim:
    sim = Sim(small_params, 2)
    sim.run(300)
    assert len(sim.cells) > 5
    return sim


def test_prune_keeps_every_living_lineage(ran_sim):
    ph = ran_sim.phylo
    before = len(ph)
    ph.prune(ran_sim.cells.node)
    assert len(ph) < before
    for nid in ran_sim.cells.node:
        x, steps = nid, 0
        while x != ROOT:
            x = ph.parent_of(x)  # raises KeyError if an ancestor was dropped
            steps += 1
            assert steps < 10_000
    # every non-root node is a living leaf, a named node, or branches
    kids: dict[int, int] = {}
    for i in range(1, len(ph)):
        kids[ph.parent[i]] = kids.get(ph.parent[i], 0) + 1
    living = set(ran_sim.cells.node)
    for nid in ph.ids[1:]:
        assert nid in living or kids.get(nid, 0) >= 2


def test_newick_shape(ran_sim):
    s = ran_sim.export_newick()
    assert s.endswith(";") and s.count("(") == s.count(")")
    depth = 0
    for ch in s:
        depth += {"(": 1, ")": -1}.get(ch, 0)
        assert depth >= 0
    tree = parse_newick(s)
    labels = sorted(lf["label"] for lf in leaves(tree))
    assert labels == sorted(f"c{i}" for i in ran_sim.cells.cell_id)
    assert tree["length"] is None
    assert all(n["length"] >= 1 for n in all_nodes(tree)[1:])


def test_mrca_of_single_cell_is_its_node(ran_sim):
    for nid in ran_sim.cells.node[:10]:
        assert ran_sim.phylo.mrca([nid]) == nid


def test_mrca_and_collapse_on_hand_tree():
    ph = Phylogeny()
    a = ph.new_node(ROOT, 0, 0, T6, 8, 8)     # 1
    b = ph.new_node(a, 5, 1, T6, 8, 8)        # 2  unary once 3's sibling dies
    c = ph.new_node(a, 5, 1, T6, 8, 8)        # 3  dead leaf
    d = ph.new_node(b, 9, 2, T6, 8, 8)        # 4
    e = ph.new_node(b, 9, 2, T6, 8, 8)        # 5
    f = ph.new_node(d, 12, 3, T6, 8, 8)       # 6  living
    g = ph.new_node(d, 12, 3, T6, 8, 8)       # 7  living
    assert ph.mrca([f, g]) == d and ph.mrca([f, e]) == b and ph.mrca([g, c]) == a
    ph.prune([f, g, e])
    assert c not in ph.index
    # a has one child (b) and isn't named or living -> collapsed; b now hangs off the root
    assert a not in ph.index and ph.parent_of(b) == ROOT
    assert ph.newick({f: 10, g: 11, e: 12}) == "(((c10:1,c11:1):1,c12:1):2);"
    ph.names[d] = "Ferro (vent)"
    ph.prune([f])
    assert ph.newick({f: 10}) == "((c10:1)Ferro__vent_:3);"
