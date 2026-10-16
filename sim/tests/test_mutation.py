import math
from types import SimpleNamespace

from primordium_sim.mutation import mutate_child, mutation_rate
from primordium_sim.rng import Rng


def _K(default_params, **over):
    return SimpleNamespace(**{**default_params.values, **over})


def test_mutation_rate_endpoints(default_params):
    K = _K(default_params)
    assert mutation_rate(K, 0.0) == K.mu_max
    assert math.isclose(mutation_rate(K, 1.0), K.mu_min, rel_tol=1e-12)  # spec formula, not exact


def test_locus_break_rate_matches_mu(default_params):
    K = _K(default_params, len_mut_scale=0.0)  # no length changes, so only locus draws clear bits
    mu = mutation_rate(K, 0.0)
    rng = Rng(11)
    n, L = 100_000, 8
    full = (1 << L) - 1
    broken = 0
    for _ in range(n):
        traits = [0.5] * 6
        L2, loci = mutate_child(K, rng, mu, L, full, traits)
        assert L2 == L
        broken += L - loci.bit_count()
    trials = n * L
    sigma = math.sqrt(mu * (1 - mu) / trials)
    assert abs(broken / trials - mu) <= 3 * sigma


def test_back_mutation_rate(default_params):
    K = _K(default_params, len_mut_scale=0.0)
    mu = mutation_rate(K, 0.0)
    rng = Rng(12)
    n, L = 50_000, 8
    repaired = sum(mutate_child(K, rng, mu, L, 0, [0.5] * 6)[1].bit_count() for _ in range(n))
    rate = mu * K.back_mut_frac
    assert abs(repaired / (n * L) - rate) <= 3 * math.sqrt(rate * (1 - rate) / (n * L))


def test_length_changes_stay_in_bounds_and_copy_bits(default_params):
    K = _K(default_params, len_mut_scale=1.0 / mutation_rate(_K(default_params), 0.0))  # always fires
    mu = mutation_rate(K, 0.0)
    rng = Rng(13)
    L, loci = K.L_init, (1 << K.L_init) - 1
    seen = set()
    for _ in range(5000):
        L, loci = mutate_child(K, rng, mu, L, loci, [0.5] * 6)
        assert K.L_min <= L <= K.L_max
        assert loci >> L == 0  # no bits above L
        seen.add(L)
    assert min(seen) == K.L_min and max(seen) > K.L_init


def test_traits_stay_in_unit_interval(default_params):
    K = _K(default_params, sigma_trait=0.5)
    rng = Rng(14)
    for _ in range(2000):
        tr = [0.0, 1.0, 0.5, 0.01, 0.99, 0.3]
        mutate_child(K, rng, 0.05, 8, 255, tr)
        assert all(0.0 <= x <= 1.0 for x in tr)
