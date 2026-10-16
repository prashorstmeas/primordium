"""Check-interval stats and ending evaluation (SIM_MODEL §13).

Sums are explicit left-to-right loops: Python's sum() uses Neumaier summation (3.12+) and
NumPy reductions are pairwise, and neither matches a plain GDScript loop.
"""

from . import world

RUNNING, WIN, EXTINCTION, ERROR_CATASTROPHE, TIMEOUT = range(5)
OUTCOME_NAMES = ("RUNNING", "WIN", "EXTINCTION", "ERROR_CATASTROPHE", "TIMEOUT")

COLUMNS = ("tick", "stage", "vent", "pop", "median_gen", "mean_p", "mean_q", "mean_h", "mean_r",
           "mean_s", "mean_m", "mean_L", "mean_func_frac", "median_p", "median_q", "median_L",
           "births", "deaths", "named_clades", "criteria_met", "streak_gens")


def mean(xs: list) -> float:
    total = 0.0
    for x in xs:
        total += x
    return total / len(xs)


def median(xs: list) -> float:
    s = sorted(xs)
    n = len(s)
    if n % 2 == 1:
        return float(s[n // 2])
    return (s[n // 2 - 1] + s[n // 2]) / 2.0


def compute_row(sim) -> dict:
    """Stats for the current tick (after the increment). Empty population gives zeros."""
    c = sim.cells
    K = sim.K
    t = sim.tick
    row: dict = {"tick": t, "stage": world.stage(K.values, t), "vent": world.vent_strength(K.values, t),
                 "pop": len(c)}
    if len(c) == 0:
        for k in COLUMNS[4:16]:
            row[k] = 0.0
    else:
        func = [c.loci[k].bit_count() / c.L[k] for k in range(len(c))]
        row["median_gen"] = median(c.gen)
        for tr in ("p", "q", "h", "r", "s", "m"):
            row["mean_" + tr] = mean(getattr(c, tr))
        row["mean_L"] = mean(c.L)
        row["mean_func_frac"] = mean(func)
        row["median_p"] = median(c.p)
        row["median_q"] = median(c.q)
        row["median_L"] = median(c.L)
    row["births"] = sim.births_since_check
    row["deaths"] = sim.deaths_since_check
    row["named_clades"] = len(sim.phylo.names)
    return row


def luca_criteria(K, row: dict) -> bool:
    return (row["vent"] == 0.0 and row["pop"] >= K.min_pop and row["median_p"] <= K.max_p
            and row["median_q"] >= K.min_q and row["median_L"] >= K.min_L
            and row["mean_func_frac"] >= K.min_func_frac)


def check(sim) -> dict:
    """Run a check at sim.tick: record a stats row and update the outcome (§13)."""
    K = sim.K
    row = compute_row(sim)
    met = False
    if row["pop"] == 0:
        sim.outcome = EXTINCTION
    else:
        if row["mean_func_frac"] < K.err_cat_frac:
            sim.err_cat_count += 1
        else:
            sim.err_cat_count = 0
        if sim.err_cat_count >= K.err_cat_checks:
            sim.outcome = ERROR_CATASTROPHE
        else:
            met = luca_criteria(K, row)
            if not met:
                sim.streak_start = -1
            else:
                if sim.streak_start < 0:
                    sim.streak_start = int(row["median_gen"])  # floor: median_gen >= 0
                if row["median_gen"] - sim.streak_start >= K.luca_generations:
                    sim.outcome = WIN
                    sim.luca_node = sim.phylo.mrca(list(sim.cells.node))
    if sim.outcome == RUNNING and sim.tick >= K.max_ticks:
        sim.outcome = TIMEOUT
    row["criteria_met"] = int(met)
    row["streak_gens"] = row["median_gen"] - sim.streak_start if sim.streak_start >= 0 else 0.0
    sim.births_since_check = 0
    sim.deaths_since_check = 0
    sim.stats_history.append(row)
    return row
