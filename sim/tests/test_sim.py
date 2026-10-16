import json

from primordium_sim import cli, stats
from primordium_sim.events import NAME_CLADE, RELOCATE, SHELTER, STRESS
from primordium_sim.sim import Sim
from primordium_sim.state import b64_to_arr, state_bytes

SCRIPT = [
    {"t": 20, "type": SHELTER, "cell_ids": [0, 1, 2, 3, 4]},
    {"t": 60, "type": RELOCATE, "cell_ids": [5, 6, 7, 8], "x": 8, "y": 12},
    {"t": 120, "type": STRESS, "x": 7, "y": 13},
    {"t": 150, "type": NAME_CLADE, "cell_ids": [9, 10], "name": "Ferro"},
    {"t": 151, "type": SHELTER, "cell_ids": [9]},  # rejected: cooldown
]


def _hashes(params, seed: int) -> list[tuple[int, str]]:
    sim = Sim(params, seed)
    for e in SCRIPT:
        sim.schedule_event(e)
    out = []
    while sim.outcome == stats.RUNNING:
        sim.step()
        if sim.tick % sim.K.check_interval == 0:
            out.append((sim.tick, sim.state_hash()))
    return out


def test_same_seed_same_hashes_different_seed_differs(small_params):
    a = _hashes(small_params, 1)
    b = _hashes(small_params, 1)
    c = _hashes(small_params, 2)
    assert len(a) >= 4
    assert a == b
    assert all(x[1] != y[1] for x, y in zip(a, c, strict=False))


def test_state_bytes_layout(small_params):
    sim = Sim(small_params, 1)
    sim.run(30)
    n_sites = sim.world.n
    n = len(sim.cells)
    expect = 8 + 5 * 8 * n_sites + 8 + n * 16 * 8 + 16 + 6 * 8 + 3 * 8 + 8 + 3 * 8 * len(sim.world.zones)
    assert len(state_bytes(sim)) == expect


def test_initial_population(default_params):
    sim = Sim(default_params, 1)
    K = sim.K
    c = sim.cells
    assert len(c) == K.n_init and c.cell_id == list(range(K.n_init))
    assert c.node == list(range(1, K.n_init + 1))
    assert all(sim.phylo.parent_of(nd) == 0 for nd in c.node)
    alk = sim.world.F[2]
    for x, y in zip(c.x, c.y, strict=True):
        a = float(alk[y * K.grid_w + x])
        assert (4.0 * a) * (1.0 - a) >= K.seed_gnat_min
    assert all(0.0 <= v <= 1.0 for col in (c.p, c.q, c.h, c.r, c.s, c.m) for v in col)
    assert abs(sum(c.p) / len(c) - K.init_p) < 0.05


def test_run_ends_with_outcome_and_stats(small_params):
    sim = Sim(small_params, 1)
    sim.run()
    assert sim.outcome != stats.RUNNING
    assert sim.tick <= sim.K.max_ticks
    rows = sim.stats_history
    assert rows and rows[-1]["tick"] == sim.tick
    assert [r["tick"] for r in rows[:-1]] == list(range(50, 50 * len(rows[:-1]) + 1, 50))
    assert set(rows[0]) == set(stats.COLUMNS)


def test_extinction_ends_immediately(small_params):
    sim = Sim(small_params.with_values(m_min=1e9), 1)  # everyone starves on tick 0
    sim.step()
    assert sim.outcome == stats.EXTINCTION and sim.tick == 1
    tick = sim.tick
    sim.step()
    assert sim.tick == tick  # step() is a no-op after the end


def test_median_and_mean():
    assert stats.median([3, 1, 2]) == 2.0
    assert stats.median([4, 1, 2, 3]) == 2.5
    assert stats.mean([0.1, 0.2, 0.3]) == ((0.1 + 0.2) + 0.3) / 3  # left to right, not compensated


def test_cli_run_writes_outputs(tmp_path, small_params):
    params_file = tmp_path / "small.compiled.json"
    import build_params as B
    from conftest import ROOT, SMALL
    raw = json.loads((ROOT / "game" / "data" / "params.json").read_text())
    params_file.write_text(json.dumps(B.compile_params(raw, "test-small", SMALL)))
    evfile = tmp_path / "events.json"
    evfile.write_text(json.dumps({"format": 1, "seed": 1, "events": SCRIPT}))
    out = tmp_path / "run"
    assert cli.main(["run", "--seed", "1", "--params", str(params_file), "--events", str(evfile),
                     "--out", str(out)]) == 0
    summary = json.loads((out / "summary.json").read_text())
    assert summary["outcome"] in stats.OUTCOME_NAMES[1:]
    assert len(summary["events"]) == len(SCRIPT)
    assert [e["accepted"] for e in summary["events"]][-1] is False
    assert (out / "tree.nwk").read_text().strip().endswith(";")
    lines = (out / "timeseries.csv").read_text().splitlines()
    assert lines[0].split(",") == list(stats.COLUMNS)
    # the same run through the library gives the same final hash
    assert summary["state_hash"] == _hashes_final(params_file, 1)


def _hashes_final(params_file, seed):
    from primordium_sim import params as P
    sim = Sim(P.load(params_file), seed)
    for e in SCRIPT:
        sim.schedule_event(e)
    sim.run()
    return sim.state_hash()


def test_dump_state_round_trips_fields(small_params):
    sim = Sim(small_params, 1)
    sim.run(10)
    d = sim.dump_state()
    assert d["state_hash"] == sim.state_hash()
    assert (b64_to_arr(d["fields"]["H2"]) == sim.world.F[0]).all()
    assert d["cells"]["cell_id"] == sim.cells.cell_id
