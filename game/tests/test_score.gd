extends "res://tests/base_test.gd"
## M10 run score, achievements and daily seed (MVP_SPEC §12.4). The cases are hand-checked and shared
## with sim/tests/test_score.py, so the Godot and Python scorers must agree.

const Score := preload("res://ui/score.gd")
const Session := preload("res://ui/session.gd")
const CASES_PATH := "res://tests/fixtures/score_cases.json"
const SMALL := "res://tests/golden/params_small.compiled.json"


func _cases() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(CASES_PATH))


## JSON numbers come back as floats; compare score parts as ints.
static func _ints(d: Dictionary) -> Dictionary:
	var out := {}
	for k: String in d:
		out[k] = int(d[k])
	return out


func test_score_matches_hand_check() -> void:
	var cases: Array = _cases()["cases"]
	check(cases.size() >= 5, "cases loaded")
	for c: Dictionary in cases:
		check_eq(_ints(Score.score(c["summary"])), _ints(c["score"]), c["name"])


func test_achievements_match_hand_check() -> void:
	for c: Dictionary in _cases()["cases"]:
		check_eq(Array(Score.achievements(c["summary"])), c["achievements"], c["name"])


func test_daily_seeds() -> void:
	var seeds: Dictionary = _cases()["daily_seeds"]
	for date: String in seeds:
		check_eq(Score.daily_seed(date), int(seeds[date]), date)
	check(Score.today_utc().length() == 10, "today is YYYY-MM-DD: " + Score.today_utc())


## A real (small-world) run: the summary carries the score inputs, and the daily tag survives save → replay.
func test_session_summary_scores_and_daily_survives_replay() -> void:
	var s := Session.new(4, [], false, SMALL)
	s.daily = "2026-10-19"
	s.run_until(1 << 30)
	var summ: Dictionary = s.summary()
	check(summ["outcome"] != "RUNNING", "small run ended: " + String(summ["outcome"]))
	check_eq(int(summ["vent_off_tick"]), int(s.params.values["stage2_end"]) + int(s.params.values["wane_ticks"]),
			"vent_off_tick")
	check(summ.has("score") and summ["score"] == Score.score(summ), "summary carries its score")
	check(Array(summ["achievements"]).has("daily"), "daily achievement")
	if not summ["luca"].is_empty():  # Godot writes {} when there is no LUCA (Python: null)
		check(summ["luca"].has("n_func"), "LUCA has n_func")
	var doc: Dictionary = JSON.parse_string(JSON.stringify(s.save_log()))
	check_eq(String(doc.get("daily", "")), "2026-10-19", "save header records daily")
	var r: RefCounted = Session.replay(doc, -1, SMALL)
	check_eq(r.daily, "2026-10-19", "replay keeps daily")
	check_eq(r.sim.state_hash(), s.sim.state_hash(), "replay hash")


func test_unlock_records_first_time_only() -> void:
	var path := "user://test_achievements.json"
	DirAccess.remove_absolute(path)
	check_eq(Score.unlock(PackedStringArray(["daily", "rescue"]), path), PackedStringArray(["daily", "rescue"]),
			"first unlock")
	check_eq(Score.unlock(PackedStringArray(["daily", "hands_off"]), path), PackedStringArray(["hands_off"]),
			"only new ones")
	check_eq(Score.load_unlocked(path).size(), 3, "three stored")
	DirAccess.remove_absolute(path)
