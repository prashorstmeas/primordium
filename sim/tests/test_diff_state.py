import copy

import diff_state as D  # tools/ is on sys.path via conftest

from primordium_sim.sim import Sim
from primordium_sim.state import arr_to_b64, b64_to_arr


def test_identical_dumps_and_first_float_difference(small_params):
    sim = Sim(small_params, 1)
    sim.run(20)
    a = sim.dump_state()
    assert D.first_diff(a, copy.deepcopy(a)) is None
    b = copy.deepcopy(a)
    energy = b64_to_arr(b["cells"]["energy"])
    energy[3] = float(energy[3]) * (1.0 + 2.0**-52)
    b["cells"]["energy"] = arr_to_b64(energy)
    msg = D.first_diff(a, b)
    assert msg is not None and msg.startswith("cell #3") and "energy" in msg


def test_scalar_difference_is_reported(small_params):
    sim = Sim(small_params, 2)
    sim.run(5)
    a = sim.dump_state()
    b = copy.deepcopy(a)
    b["rng"] = [b["rng"][0] ^ 1, *b["rng"][1:]]
    assert D.first_diff(a, b).startswith("rng")
