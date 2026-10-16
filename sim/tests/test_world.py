import numpy as np

from primordium_sim import world as W
from primordium_sim.events import STRESS
from primordium_sim.rng import Rng
from primordium_sim.sim import Sim


def test_diffusion_conserves_mass_with_no_flux_edges():
    w, h = 64, 64
    r = Rng(5)
    F0 = np.array([r.uniform() for _ in range(w * h)])
    for D in (0.05, 0.20, 0.24):
        F = F0.copy()
        for _ in range(1000):
            F = W.diffuse(F, D, w, h)
        assert abs(F.sum() - F0.sum()) / F0.sum() <= 1e-12
        assert F.std() < F0.std()  # it actually diffused


def test_vent_schedule():
    v = {"stage1_end": 100, "stage2_end": 200, "flicker_period": 40, "flicker_amp": 0.25, "wane_ticks": 100}
    assert W.vent_strength(v, 0) == 1.0 and W.stage(v, 99) == 1
    assert W.vent_strength(v, 100) == 1.0 and W.vent_strength(v, 119) == 1.0
    assert W.vent_strength(v, 120) == 0.75 and W.vent_strength(v, 139) == 0.75
    assert W.vent_strength(v, 140) == 1.0 and W.stage(v, 199) == 2
    assert W.vent_strength(v, 200) == 1.0 and W.stage(v, 200) == 3
    assert W.vent_strength(v, 250) == 0.5
    assert W.vent_strength(v, 299) > 0.0
    assert W.vent_strength(v, 300) == 0.0 and W.vent_strength(v, 5000) == 0.0


def test_boundary_values_hold_after_every_tick(small_params):
    sim = Sim(small_params, 4)
    K = sim.K
    wd = sim.world
    sim.schedule_event({"t": 150, "type": STRESS, "x": 8, "y": 15})  # a heat zone over the vent
    for _ in range(320):
        sim.step()
        t = sim.tick - 1
        v = W.vent_strength(K.values, t)
        F = wd.F
        occupied = np.zeros(wd.n, dtype=bool)
        occupied[np.array(sim.cells.y, dtype=int) * K.grid_w + np.array(sim.cells.x, dtype=int)] = True
        # ALK and HEAT are never consumed by cells, so they hold at every Dirichlet site.
        assert np.all(F[W.ALK][wd.top] == 0.0) and np.all(F[W.HEAT][wd.top] == 0.0)
        assert np.all(F[W.ALK][wd.vent] == K.alk_vent * v)
        assert np.all(F[W.HEAT][wd.vent] == K.heat_vent * v)
        # H2, CO2 and ORG hold wherever no cell has fed this tick.
        top = wd.top[~occupied[wd.top]]
        assert np.all(F[W.H2][top] == 0.0) and np.all(F[W.ORG][top] == 0.0)
        assert np.all(F[W.CO2][top] == K.co2_ocean)
        vent = wd.vent[~occupied[wd.vent]]
        assert np.all(F[W.H2][vent] == K.h2_seep + (K.h2_vent - K.h2_seep) * v)
        seep = wd.seep[~occupied[wd.seep]]
        assert np.all(F[W.H2][seep] == K.h2_seep)
    assert sim.event_log[0]["accepted"]


def test_stress_zone_heats_interior_and_expires(small_params):
    sim = Sim(small_params, 4)
    K = sim.K
    sim.schedule_event({"t": 0, "type": STRESS, "x": 8, "y": 8})
    sim.step()
    assert sim.world.zones == [[8, 8, K.stress_duration]]
    site = 8 * K.grid_w + 8
    ref = Sim(small_params, 4)
    ref.step()
    assert sim.world.F[W.HEAT][site] > ref.world.F[W.HEAT][site]
    while sim.tick < K.stress_duration + 1:
        sim.step()
    assert sim.world.zones == []
