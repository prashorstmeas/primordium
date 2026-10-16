"""Energy, growth, death and movement scoring (SIM_MODEL §8, §9, §11).

Expressions keep the spec's left-to-right order. min() follows Python's rule
(first argument unless a later one is strictly smaller), written out so the port matches.
"""


def site_score(K, p: float, q: float, h: float, alk: float, h2: float, co2: float, org: float,
               heat: float) -> float:
    """Movement score of one site for one cell (§11). Consumes nothing."""
    g_nat = (4.0 * alk) * (1.0 - alk)
    sub = co2 if co2 < h2 else h2
    dh = h - heat
    return (((K.k_nat * p) * g_nat
             + (((K.k_pump * q) * (1.0 - p)) * sub) / (K.km_sub + sub))
            + ((K.k_org * p) * org) / (K.km_org + org)) - (K.c_heat * dh) * dh


def energy_delta(K, c: int, p: float, q: float, h: float, m: float, L: int, n_func: int, mass: float,
                 sheltered: bool, H2: list, CO2: list, ALK: list, HEAT: list, ORG: list) -> float:
    """income - cost for one cell at site c (§8). Consumes H2, CO2 and ORG at c."""
    alk = ALK[c]
    g_nat = (4.0 * alk) * (1.0 - alk)
    e_nat = (K.k_nat * p) * g_nat

    h2 = H2[c]
    co2 = CO2[c]
    sub = co2 if co2 < h2 else h2
    e_pmax = (((K.k_pump * q) * (1.0 - p)) * sub) / (K.km_sub + sub)
    need = K.c_sub * e_pmax
    take = need
    if h2 < take:
        take = h2
    if co2 < take:
        take = co2
    e_pump = (e_pmax * take) / need if need > 0.0 else 0.0
    H2[c] = h2 - take
    CO2[c] = co2 - take

    org = ORG[c]
    up = ((K.k_org * p) * org) / (K.km_org + org)
    take_o = org if org < up else up
    ORG[c] = org - take_o
    e_org = take_o

    income = ((e_nat + e_pump) + e_org) * (1.0 + K.beta_locus * n_func)

    dh = h - HEAT[c]
    cost = ((((mass * (K.c_base + K.c_leak * p) + K.c_pump * q) + (K.c_heat * dh) * dh)
             + K.c_locus * L) + K.c_move * m)
    if sheltered:
        cost = cost * K.shelter_cost_mult
    return income - cost
