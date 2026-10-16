import math

from primordium_sim.rng import M, Rng


def test_known_seed_state_is_masked_and_nonzero():
    for s in (0, 1, 42, 123456789, 0x9E3779B9):
        r = Rng(s)
        st = r.get_state()
        assert all(0 <= v <= M for v in st)
        assert any(st)


def test_same_seed_same_stream_different_seed_differs():
    a, b, c = Rng(7), Rng(7), Rng(8)
    xs = [a.next_u32() for _ in range(100)]
    assert xs == [b.next_u32() for _ in range(100)]
    assert xs != [c.next_u32() for _ in range(100)]


def test_get_set_state_round_trip():
    r = Rng(42)
    for _ in range(10):
        r.next_u32()
    st = r.get_state()
    expect = [r.next_u32() for _ in range(50)]
    r2 = Rng(0)
    r2.set_state(st)
    assert [r2.next_u32() for _ in range(50)] == expect


def test_uniform_mean():
    r = Rng(1)
    n = 10**6
    total = 0.0
    for _ in range(n):
        u = r.uniform()
        assert 0.0 <= u < 1.0
        total += u
    assert abs(total / n - 0.5) <= 0.002


def test_irwin_hall_moments():
    r = Rng(2)
    n = 10**5
    xs = [r.irwin_hall() for _ in range(n)]
    mean = sum(xs) / n
    var = sum((x - mean) ** 2 for x in xs) / (n - 1)
    assert abs(mean) <= 0.01
    assert abs(var - 1.0) <= 0.02
    assert max(abs(x) for x in xs) <= 2.0 * math.sqrt(3.0)


def test_randint_in_range():
    r = Rng(3)
    for n in (1, 2, 3, 7, 49, 100, 3000, 2**31):
        for _ in range(20000):
            k = r.randint(n)
            assert 0 <= k < n
