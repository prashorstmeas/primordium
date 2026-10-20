"""Run score, achievements and the daily seed (MVP_SPEC §12.4).

Everything here reads a finished run's summary.json and uses integer arithmetic only, so the game
(game/ui/score.gd) gives the same numbers. Not part of the sim: nothing here touches state or RNG.
"""

import datetime as dt
import hashlib

BASE = {"WIN": 1000, "TIMEOUT": 300, "ERROR_CATASTROPHE": 100, "EXTINCTION": 0}
SPEED_MAX = 500
SPEED_SPAN = 40000  # ticks after the vent dies over which the speed points fall to 0
HAND_MAX = 300
HAND_PER_ACTION = 60
QUALITY_MAX = 200
HANDS_OFF_MAX_ACTIONS = 3
FAST_LUCA_TICKS = 10000  # a WIN within this many ticks of the vent dying
RESCUE_MIN_PAYOUT = 95  # a bet named at ≤ 5% share that paid out
ACHIEVEMENTS = ("hands_off", "no_shelter", "rescue", "fast_luca", "daily")


def actions(summary: dict) -> int:
    """Accepted player actions, not counting NAME_CLADE (naming is a bet, not a hand on the world)."""
    return sum(1 for e in summary.get("events", []) if e["accepted"] and e["type"] != "NAME_CLADE")


def score(summary: dict) -> dict[str, int]:
    """Score components and total for a finished run."""
    outcome = summary["outcome"]
    win = outcome == "WIN"
    luca = summary.get("luca") or {}
    after_vent = max(0, int(summary["end_tick"]) - int(summary["vent_off_tick"]))
    parts = {
        "base": BASE.get(outcome, 0),
        "speed": max(0, SPEED_MAX - SPEED_MAX * after_vent // SPEED_SPAN) if win else 0,
        "hand": max(0, HAND_MAX - HAND_PER_ACTION * actions(summary)) if outcome != "EXTINCTION" else 0,
        "quality": QUALITY_MAX * int(luca["n_func"]) // int(luca["L"]) if win and luca.get("L") else 0,
        "bets": int(summary.get("bet_total", 0)),
    }
    parts["total"] = sum(parts.values())
    return parts


def achievements(summary: dict) -> list[str]:
    """Achievement ids this run earned, in ACHIEVEMENTS order."""
    win = summary["outcome"] == "WIN"
    accepted = [e for e in summary.get("events", []) if e["accepted"]]
    got = {
        "hands_off": win and actions(summary) <= HANDS_OFF_MAX_ACTIONS,
        "no_shelter": win and not any(e["type"] == "SHELTER" for e in accepted),
        "rescue": any(int(b["payout"]) >= RESCUE_MIN_PAYOUT for b in summary.get("bets", [])),
        "fast_luca": win and int(summary["end_tick"]) - int(summary["vent_off_tick"]) <= FAST_LUCA_TICKS,
        "daily": bool(summary.get("daily")),
    }
    return [a for a in ACHIEVEMENTS if got[a]]


def daily_seed(date: dt.date) -> int:
    """Seed of the day: sha256("primordium-daily-YYYY-MM-DD"), first 4 bytes big-endian, mod 999999, + 1."""
    digest = hashlib.sha256(f"primordium-daily-{date.isoformat()}".encode()).digest()
    return int.from_bytes(digest[:4], "big") % 999999 + 1


def today_utc() -> dt.date:
    return dt.datetime.now(dt.UTC).date()
