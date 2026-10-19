"""Run score, achievements and daily seed (MVP_SPEC §12.4) against the shared hand-checked cases,
which game/tests/test_score.gd also reads."""

import datetime as dt
import json
from pathlib import Path

import pytest

from primordium_sim import score as S

CASES = json.loads((Path(__file__).resolve().parents[2] / "game/tests/fixtures/score_cases.json").read_text())


@pytest.mark.parametrize("case", CASES["cases"], ids=lambda c: c["name"])
def test_score_matches_hand_check(case):
    assert S.score(case["summary"]) == case["score"]


@pytest.mark.parametrize("case", CASES["cases"], ids=lambda c: c["name"])
def test_achievements_match_hand_check(case):
    assert S.achievements(case["summary"]) == case["achievements"]


def test_daily_seeds():
    for date, seed in CASES["daily_seeds"].items():
        assert S.daily_seed(dt.date.fromisoformat(date)) == seed
    assert len(set(CASES["daily_seeds"].values())) == len(CASES["daily_seeds"])


def test_daily_cli(capsys):
    from primordium_sim.cli import main

    assert main(["daily", "--date", "2030-07-04"]) == 0
    assert capsys.readouterr().out.strip() == str(CASES["daily_seeds"]["2030-07-04"])


def test_summary_has_score_inputs(tmp_path):
    from primordium_sim.cli import run_one

    s = run_one(2, 200, None, [], tmp_path)
    assert s["vent_off_tick"] == 9500
    sc = S.score({**s, "outcome": "TIMEOUT"})  # a run cut short still scores; RUNNING is not an outcome
    assert sc["total"] == sc["base"] + sc["hand"]
