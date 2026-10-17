from primordium_sim.events import NAME_CLADE, RELOCATE, RELOCATE_OFFSETS, SHELTER, STRESS
from primordium_sim.sim import Sim


def test_relocation_offsets():
    assert len(RELOCATE_OFFSETS) == 49 == len(set(RELOCATE_OFFSETS))
    assert RELOCATE_OFFSETS[0] == (0, 0)
    assert RELOCATE_OFFSETS[1:5] == ((0, -1), (-1, 0), (1, 0), (0, 1))
    keys = [(dx * dx + dy * dy, dy, dx) for dx, dy in RELOCATE_OFFSETS]
    assert keys == sorted(keys)
    assert all(abs(dx) <= 3 and abs(dy) <= 3 for dx, dy in RELOCATE_OFFSETS)


def _sim(small_params, **over) -> Sim:
    # Outlive the 500-tick cooldowns: keep the vent on (no stage-3 bottleneck) and the run going.
    return Sim(small_params.with_values(max_ticks=5000, stage2_end=5000, **over), 3)


def _apply(sim: Sim, evt: dict) -> dict:
    sim.queue_event(evt)
    sim.step()
    return sim.event_log[-1]


def test_queue_event_stamps_current_tick(small_params):
    sim = _sim(small_params)
    sim.run(5)
    res = _apply(sim, {"type": STRESS, "x": 1, "y": 1})
    assert res["t"] == 5 and res["accepted"]


def test_shelter_and_cooldown(small_params):
    sim = _sim(small_params)
    K = sim.K
    ids = sim.cells.cell_id[:3]
    assert _apply(sim, {"type": SHELTER, "cell_ids": ids})["accepted"]
    pos = sim.cell_positions()
    assert all(sim.cells.shelter_until[pos[i]] == K.shelter_duration for i in ids if i in pos)
    res = _apply(sim, {"type": SHELTER, "cell_ids": sim.cells.cell_id[:1]})
    assert not res["accepted"] and res["reason"] == "cooldown"
    sim.run(K.shelter_cooldown - sim.tick)
    assert _apply(sim, {"type": SHELTER, "cell_ids": sim.cells.cell_id[:1]})["accepted"]


def test_dead_and_unknown_ids(small_params):
    sim = _sim(small_params)
    res = _apply(sim, {"type": SHELTER, "cell_ids": [10_000, -1]})
    assert not res["accepted"] and res["reason"] == "no living cells"
    assert sim.cooldown_ready[SHELTER] == 0  # rejection doesn't start the cooldown
    live = sim.cells.cell_id[0]
    assert _apply(sim, {"type": SHELTER, "cell_ids": [10_000, live]})["accepted"]
    assert sim.cells.shelter_until[sim.cell_positions()[live]] > 0


def test_relocate_validation_and_placement(small_params):
    sim = _sim(small_params, relocate_max=10)
    K = sim.K
    ids = sim.cells.cell_id[:11]
    res = _apply(sim, {"type": RELOCATE, "cell_ids": ids, "x": 3, "y": 3})
    assert not res["accepted"] and res["reason"] == "too many cells"
    res = _apply(sim, {"type": RELOCATE, "cell_ids": ids[:10], "x": 16, "y": 3})
    assert not res["accepted"] and res["reason"] == "target out of bounds"
    # Place directly (no tick afterwards) to inspect positions before cells move.
    from primordium_sim.events import apply_event
    ids = sorted(sim.cells.cell_id[:7])
    ok, _ = apply_event(sim, {"t": sim.tick, "type": RELOCATE, "cell_ids": ids[::-1], "x": 0, "y": 5})
    assert ok
    pos = sim.cell_positions()
    got = [(sim.cells.x[pos[i]], sim.cells.y[pos[i]]) for i in ids]
    # k_per_site = 3: (0,5) x3, then (0,4) x3 [offset (0,-1)], (-1,0) is off-grid, then (1,5)
    assert K.k_per_site == 3
    assert got == [(0, 5)] * 3 + [(0, 4)] * 3 + [(1, 5)]
    ok, reason = apply_event(sim, {"t": sim.tick, "type": RELOCATE, "cell_ids": ids, "x": 0, "y": 5})
    assert not ok and reason == "cooldown"


def test_name_clade_cap_and_length(small_params):
    sim = _sim(small_params, max_named_clades=2)
    cid = sim.cells.cell_id
    assert not _apply(sim, {"type": NAME_CLADE, "cell_ids": cid[:1], "name": ""})["accepted"]
    assert not _apply(sim, {"type": NAME_CLADE, "cell_ids": cid[:1], "name": "x" * 25})["accepted"]
    assert _apply(sim, {"type": NAME_CLADE, "cell_ids": cid[:1], "name": "x" * 24})["accepted"]
    assert _apply(sim, {"type": NAME_CLADE, "cell_ids": cid[1:3], "name": "Ferro"})["accepted"]
    res = _apply(sim, {"type": NAME_CLADE, "cell_ids": cid[3:4], "name": "Third"})
    assert not res["accepted"] and res["reason"] == "name cap reached"
    assert len(sim.phylo.names) == 2
    assert "Ferro" in sim.export_newick()


def test_unknown_type_and_bad_payload(small_params):
    sim = _sim(small_params)
    assert _apply(sim, {"type": "NUKE"})["reason"] == "unknown type"
    assert _apply(sim, {"type": STRESS, "x": "a", "y": 1})["reason"] == "bad payload"
    assert _apply(sim, {"type": SHELTER, "cell_ids": "1,2"})["reason"] == "bad payload"
