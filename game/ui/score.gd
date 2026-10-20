extends RefCounted
## Run score, achievements and the daily seed (MVP_SPEC §12.4). Reads a finished run's summary
## (Session.summary() or a summary.json) with integer arithmetic only, so it matches the Python
## scorer (sim/src/primordium_sim/score.py) exactly. UI-side: nothing here touches the sim.

const BASE := {"WIN": 1000, "TIMEOUT": 300, "ERROR_CATASTROPHE": 100, "EXTINCTION": 0}
const SPEED_MAX := 500
const SPEED_SPAN := 40000  # ticks after the vent dies over which the speed points fall to 0
const HAND_MAX := 300
const HAND_PER_ACTION := 60
const QUALITY_MAX := 200
const HANDS_OFF_MAX_ACTIONS := 3
const FAST_LUCA_TICKS := 10000  # a WIN within this many ticks of the vent dying
const RESCUE_MIN_PAYOUT := 95  # a bet named at ≤ 5% share that paid out
const ACHIEVEMENTS: PackedStringArray = ["hands_off", "no_shelter", "rescue", "fast_luca", "daily"]
const ACHIEVEMENT_NAMES := {
	"hands_off": "Hands off: a LUCA with at most 3 actions",
	"no_shelter": "No shelter: a LUCA without sheltering",
	"rescue": "Rescue: a clade named at 5% or less took over",
	"fast_luca": "Fast LUCA: within 10,000 ticks of the vent dying",
	"daily": "Daily: finished the seed of the day",
}
const PART_NAMES := {"base": "Outcome", "speed": "LUCA speed", "hand": "Minimal hand", "quality": "LUCA quality",
		"bets": "Bets"}
const ACHIEVEMENTS_PATH := "user://achievements.json"


## Accepted player actions, not counting NAME_CLADE (naming is a bet, not a hand on the world).
static func actions(summary: Dictionary) -> int:
	var n := 0
	for e: Dictionary in summary.get("events", []):
		if e["accepted"] and e["type"] != "NAME_CLADE":
			n += 1
	return n


## Score components and total for a finished run.
@warning_ignore("integer_division")
static func score(summary: Dictionary) -> Dictionary:
	var outcome := String(summary["outcome"])
	var win := outcome == "WIN"
	var luca: Variant = summary.get("luca")
	var after_vent := maxi(0, int(summary["end_tick"]) - int(summary["vent_off_tick"]))
	var parts := {
		"base": int(BASE.get(outcome, 0)),
		"speed": maxi(0, SPEED_MAX - SPEED_MAX * after_vent / SPEED_SPAN) if win else 0,
		"hand": maxi(0, HAND_MAX - HAND_PER_ACTION * actions(summary)) if outcome != "EXTINCTION" else 0,
		"quality": 0,
		"bets": int(summary.get("bet_total", 0)),
	}
	if win and luca is Dictionary and int(luca.get("L", 0)) > 0:
		parts["quality"] = QUALITY_MAX * int(luca["n_func"]) / int(luca["L"])
	parts["total"] = int(parts["base"]) + int(parts["speed"]) + int(parts["hand"]) + int(parts["quality"]) \
			+ int(parts["bets"])
	return parts


## Achievement ids this run earned, in ACHIEVEMENTS order.
static func achievements(summary: Dictionary) -> PackedStringArray:
	var win := String(summary["outcome"]) == "WIN"
	var shelter := false
	for e: Dictionary in summary.get("events", []):
		if e["accepted"] and e["type"] == "SHELTER":
			shelter = true
	var rescue := false
	for b: Dictionary in summary.get("bets", []):
		if int(b["payout"]) >= RESCUE_MIN_PAYOUT:
			rescue = true
	var got := {
		"hands_off": win and actions(summary) <= HANDS_OFF_MAX_ACTIONS,
		"no_shelter": win and not shelter,
		"rescue": rescue,
		"fast_luca": win and int(summary["end_tick"]) - int(summary["vent_off_tick"]) <= FAST_LUCA_TICKS,
		"daily": String(summary.get("daily", "")) != "",
	}
	var out := PackedStringArray()
	for a in ACHIEVEMENTS:
		if got[a]:
			out.append(a)
	return out


## Seed of the day: first 4 bytes of sha256("primordium-daily-YYYY-MM-DD"), big-endian, mod 999999, + 1.
static func daily_seed(date: String) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("primordium-daily-" + date).to_utf8_buffer())
	var d := ctx.finish()
	var x := (d[0] << 24) | (d[1] << 16) | (d[2] << 8) | d[3]
	return x % 999999 + 1


## Today's date in UTC as YYYY-MM-DD.
static func today_utc() -> String:
	return Time.get_date_string_from_system(true)


## Unlocked achievements on this machine: id -> first date (YYYY-MM-DD).
static func load_unlocked(path: String = ACHIEVEMENTS_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return doc if doc is Dictionary else {}


## Record this run's achievements. Returns the ones unlocked for the first time.
static func unlock(ids: PackedStringArray, path: String = ACHIEVEMENTS_PATH) -> PackedStringArray:
	var have := load_unlocked(path)
	var fresh := PackedStringArray()
	for a in ids:
		if not have.has(a):
			have[a] = today_utc()
			fresh.append(a)
	if not fresh.is_empty():
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(have, " ") + "\n")
		f.close()
	return fresh
