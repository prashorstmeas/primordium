"""xoshiro128** RNG: seed, next_u32, uniform, randint, irwin_hall (ARCHITECTURE §4.1, SIM_MODEL §7).

All arithmetic is masked to 32 bits so it matches the int64 GDScript port exactly.
"""

import math

M = 0xFFFFFFFF
_SQRT3 = math.sqrt(3.0)  # sqrt is correctly rounded, so this matches Godot's sqrt(3.0)


def _rotl(x: int, k: int) -> int:
    return ((x << k) | (x >> (32 - k))) & M


class Rng:
    __slots__ = ("s0", "s1", "s2", "s3")

    def __init__(self, seed: int = 0) -> None:
        self.s0 = self.s1 = self.s2 = self.s3 = 0
        self.seed(seed)

    def seed(self, s: int) -> None:
        x = (s ^ 0x9E3779B9) & M
        if x == 0:
            x = 0x6D2B79F5
        st = []
        for _ in range(4):
            x ^= (x << 13) & M
            x ^= x >> 17
            x ^= (x << 5) & M
            st.append(x)
        self.s0, self.s1, self.s2, self.s3 = st

    def next_u32(self) -> int:
        s0, s1, s2, s3 = self.s0, self.s1, self.s2, self.s3
        result = (_rotl((s1 * 5) & M, 7) * 9) & M
        t = (s1 << 9) & M
        s2 ^= s0
        s3 ^= s1
        s1 ^= s2
        s0 ^= s3
        s2 ^= t
        s3 = _rotl(s3, 11)
        self.s0, self.s1, self.s2, self.s3 = s0, s1, s2, s3
        return result

    def uniform(self) -> float:
        return self.next_u32() / 4294967296.0

    def randint(self, n: int) -> int:
        return int(math.floor(self.uniform() * n))

    def irwin_hall(self) -> float:
        u1 = self.uniform()
        u2 = self.uniform()
        u3 = self.uniform()
        u4 = self.uniform()
        return ((((u1 + u2) + u3) + u4) - 2.0) * _SQRT3

    def get_state(self) -> list[int]:
        return [self.s0, self.s1, self.s2, self.s3]

    def set_state(self, st: list[int]) -> None:
        self.s0, self.s1, self.s2, self.s3 = (int(v) & M for v in st)
