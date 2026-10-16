"""Division and child mutation, in spec draw order (SIM_MODEL §10, §7)."""

from .rng import Rng


def mutation_rate(K, r: float) -> float:
    return K.mu_max - r * (K.mu_max - K.mu_min)


def clamp01(x: float) -> float:
    if x < 0.0:
        return 0.0
    if x > 1.0:
        return 1.0
    return x


def mutate_child(K, rng: Rng, mu: float, L: int, loci: int, traits: list[float]) -> tuple[int, int]:
    """Mutate a child copy in place of `traits`; returns the new (L, loci).

    Draws, in order: one per locus 0..L-1; one for length change, then (if it fires) one
    for duplicate-vs-delete and, on duplicate, one for the source locus; then per trait
    p q h r s m one "mutates?" draw plus four Irwin-Hall draws if it does.
    """
    uniform = rng.uniform
    back = mu * K.back_mut_frac
    for i in range(L):
        u = uniform()
        if (loci >> i) & 1:
            if u < mu:
                loci &= ~(1 << i)
        elif u < back:
            loci |= 1 << i

    p_len = mu * K.len_mut_scale
    if not p_len < 1.0:
        p_len = 1.0
    if uniform() < p_len:
        u2 = uniform()
        if u2 < 0.5 and L < K.L_max:
            j = rng.randint(L)
            loci |= ((loci >> j) & 1) << L
            L += 1
        elif L > K.L_min:
            loci &= ~(1 << (L - 1))
            L -= 1

    p_trait = mu * K.trait_mut_scale
    if not p_trait < 1.0:
        p_trait = 1.0
    for k in range(6):
        if uniform() < p_trait:
            traits[k] = clamp01(traits[k] + K.sigma_trait * rng.irwin_hall())
    return L, loci
