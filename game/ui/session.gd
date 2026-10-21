extends RefCounted
## One play session: the Sim, the issued-event log, vent map, mutators, prediction bets, the "History
## without you" twin, export and replay (MVP_SPEC §8, §12; ARCHITECTURE §6, §8).
## No UI here, so tests drive it headless. The UI calls issue() and step() only.

const Params := preload("res://sim/params.gd")
const Sim := preload("res://sim/sim.gd")
const Stats := preload("res://sim/stats.gd")
const Cells := preload("res://sim/cells.gd")
const Snapshot := preload("res://sim/snapshot.gd")
const Score := preload("res://ui/score.gd")

const MUTATORS_PATH := "res://data/mutators.compiled.json"
const MAPS_PATH := "res://data/maps.json"
const DEFAULT_MAP := "default"
const BET_THRESHOLD := 0.5  # a bet pays if the named clade holds >= 50% of living cells (§12.1)
const NODE_TRAITS: PackedStringArray = ["p", "q", "h", "r", "s", "m"]
const SNAPSHOT_EVERY := 1000  # ticks (MILESTONES M7)
const SNAPSHOT_CAP := 30

var sim: Sim
var params: RefCounted
var run_seed: int
var map_id := DEFAULT_MAP  # vent map (MILESTONES M11): which compiled params the run uses
var mutator_ids: PackedStringArray = []
var dev_overrides: Dictionary = {}  # launch --set overrides (playtesting only), applied after mutators
var daily := ""  # "YYYY-MM-DD" when this is the seed of the day (MVP_SPEC §12.4), else ""
var params_path := ""
var snapshot_every := SNAPSHOT_EVERY  # tests use a shorter interval on the small world
var snapshots: Array[PackedByteArray] = []  # compressed full states, oldest first
var snapshot_ticks := PackedInt64Array()
var branch_tick := 0  # 0 for an original run; the rewind tick for a branch
var disabled: PackedStringArray = []  # event types disabled by mutators
var log_events: Array[Dictionary] = []  # every event the player issued, with its tick
var bets: Dictionary = {}  # named node -> {name, tick, share}
var _pending_bets: Array[Dictionary] = []  # NAME_CLADE issued this tick, awaiting acceptance
var _log_seen := 0  # sim.event_log entries already processed

# Twin ("History without you"): its own Sim on a worker thread, never ahead of the main run.
# Without thread support (single-threaded Web export) or with --twin=inline, the twin is
# stepped inline instead: the UI calls step_twin() with what is left of each frame's budget.
static var inline_twin := not OS.has_feature("threads") or OS.get_cmdline_user_args().has("--twin=inline")
var twin: Sim
var _twin_thread: Thread
var _twin_inline := false  # true while an inline twin is still running
var _twin_mutex := Mutex.new()
var _twin_target := 0
var _twin_stop := false
var _twin_tick := 0


static func load_mutators() -> Dictionary:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(MUTATORS_PATH))
	assert(doc is Dictionary, "cannot read " + MUTATORS_PATH + "; run make params")
	var out := {}
	for m: Dictionary in doc["mutators"]:
		var over := {}
		for k: String in m["ints"]:
			over[k] = int(m["ints"][k])
		for k: String in m["floats"]:
			over[k] = preload("res://sim/state.gd").hex_to_f64(m["floats"][k])
		out[m["id"]] = {"name": m["name"], "description": m["description"], "overrides": over,
				"disable": PackedStringArray(m["disable"])}
	return out


## Vent maps in picker order, `default` first: [{id, name, description, overrides}]. Only the id,
## name and description are read here; each map's values come from its own compiled params file.
static func load_maps() -> Array:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAPS_PATH))
	assert(doc is Array, "cannot read " + MAPS_PATH)
	return doc


static func map_name(id: String) -> String:
	for m: Dictionary in load_maps():
		if m["id"] == id:
			return m["name"]
	return id


## Compiled params for a map ("" if this build doesn't have it).
static func map_path(id: String) -> String:
	if id == DEFAULT_MAP:
		return Params.default_path()
	var path := "res://data/params.%s.compiled.json" % id
	return path if FileAccess.file_exists(path) else ""


static func build_params(ids: PackedStringArray, path: String = "") -> RefCounted:
	var base: RefCounted = Params.load_file(path if path != "" else Params.default_path())
	if ids.is_empty():
		return base
	var table := load_mutators()
	var over := {}
	for mid in ids:
		assert(table.has(mid), "unknown mutator " + mid)
		over.merge(table[mid]["overrides"], true)
	return base.with_values(over)


## `params_path` (tests) replaces the map's compiled params; otherwise the map picks them.
func _init(seed_value: int, mutators: PackedStringArray = [], with_twin: bool = false,
		params_path: String = "", overrides: Dictionary = {}, map: String = DEFAULT_MAP) -> void:
	run_seed = seed_value
	mutator_ids = mutators
	dev_overrides = overrides
	map_id = map
	self.params_path = params_path if params_path != "" else map_path(map)
	assert(self.params_path != "", "unknown map " + map)
	params = _with_dev(build_params(mutators, self.params_path))
	if not mutators.is_empty():
		var table := load_mutators()
		for mid in mutators:
			for e in table[mid]["disable"]:
				if not disabled.has(e):
					disabled.append(e)
	sim = Sim.new(params, seed_value)
	if with_twin:
		_start_twin()  # its own params object, so no Dictionary is shared across threads


func _with_dev(p: RefCounted) -> RefCounted:
	if dev_overrides.is_empty():
		return p
	var typed := {}  # JSON round trips turn ints into floats; restore each param's own type
	for k: String in dev_overrides:
		typed[k] = int(dev_overrides[k]) if typeof(p.values[k]) == TYPE_INT else float(dev_overrides[k])
	dev_overrides = typed
	return p.with_values(typed)


## Parse "key=value" launch overrides, typed like the params they replace. Godot-only and for
## playtesting: decimal text never crosses to Python here (ARCHITECTURE §3 rule 5).
static func parse_overrides(items: PackedStringArray, base: RefCounted) -> Dictionary:
	var out := {}
	for item in items:
		var kv := item.split("=", true, 1)
		assert(kv.size() == 2 and base.values.has(kv[0]), "bad --set " + item)
		out[kv[0]] = int(kv[1]) if typeof(base.values[kv[0]]) == TYPE_INT else float(kv[1])
	return out


# --- player input ----------------------------------------------------------------------

## Queue a player event for the next tick. Returns "" or why it was refused before reaching the
## sim (a disabled action). Cooldowns and payload checks are the sim's job (logged as rejected).
func issue(evt: Dictionary) -> String:
	if disabled.has(String(evt.get("type", ""))):
		return "disabled by a mutator"
	var e := evt.duplicate(true)
	e["t"] = sim.tick
	log_events.append(e)
	if e.get("type") == "NAME_CLADE":
		_pending_bets.append(_bet_candidate(e))
	sim.queue_event(evt)
	return ""


## The bet a NAME_CLADE would place if accepted: computed now, because a queued event applies at
## the start of the next step, before anything else changes the state.
func _bet_candidate(e: Dictionary) -> Dictionary:
	var ids := PackedInt64Array()
	if e.get("cell_ids") is Array:
		for v: Variant in e["cell_ids"]:
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				ids.append(int(v))
	var pos := sim.cell_positions()
	var nodes := PackedInt64Array()
	for cid in ids:
		if pos.has(cid):
			nodes.append(sim.cells.node[pos[cid]])
	if nodes.is_empty():
		return {}
	var node := sim.phylo.mrca(nodes)
	return {"node": node, "name": String(e.get("name", "")), "tick": sim.tick, "share": clade_share(node)}


# --- stepping --------------------------------------------------------------------------

func step() -> void:
	if sim.outcome != Stats.RUNNING:
		return
	var had_pending := not _pending_bets.is_empty()
	sim.step()
	if had_pending:
		_settle_bets()
	if sim.tick % snapshot_every == 0 and sim.outcome == Stats.RUNNING and not replaying:
		_take_snapshot()
	_log_seen = sim.event_log.size()
	if twin != null:
		_twin_mutex.lock()
		_twin_target = sim.tick
		_twin_mutex.unlock()


func run_until(t: int) -> void:
	while sim.outcome == Stats.RUNNING and sim.tick < t:
		step()


func _settle_bets() -> void:
	var k := 0
	for i in range(_log_seen, sim.event_log.size()):
		var entry: Dictionary = sim.event_log[i]
		if entry.get("type") != "NAME_CLADE":
			continue
		var cand: Dictionary = _pending_bets[k] if k < _pending_bets.size() else {}
		k += 1
		if entry["accepted"] and not cand.is_empty():
			bets[cand["node"]] = cand  # renaming a node replaces its bet
	_pending_bets.clear()


# --- snapshots and branches (M7) --------------------------------------------------------

func _take_snapshot() -> void:
	snapshots.append(Snapshot.capture(sim))
	snapshot_ticks.append(sim.tick)
	if snapshots.size() > SNAPSHOT_CAP:
		_thin_snapshots()


## Over the cap: drop every second snapshot among the older half, so early rewinds stay possible
## in long runs while recent ones stay dense.
func _thin_snapshots() -> void:
	var keep_s: Array[PackedByteArray] = []
	var keep_t := PackedInt64Array()
	@warning_ignore("integer_division")
	var half: int = snapshots.size() / 2
	for i in snapshots.size():
		if i < half and i % 2 == 1:
			continue
		keep_s.append(snapshots[i])
		keep_t.append(snapshot_ticks[i])
	snapshots = keep_s
	snapshot_ticks = keep_t


## A new branch from snapshot `i`: same seed, mutators and overrides; the event log, bets and
## snapshots fork at the snapshot's tick. It gets its own twin, since it may run longer.
func branch(i: int, with_twin: bool = true) -> RefCounted:
	var b: RefCounted = load("res://ui/session.gd").new(run_seed, mutator_ids, false, params_path, dev_overrides, map_id)
	var t: int = snapshot_ticks[i]
	b.sim = Snapshot.restore(b.params, run_seed, snapshots[i])
	b.branch_tick = t
	b.snapshot_every = snapshot_every
	b.daily = daily
	for e in log_events:
		if int(e["t"]) < t:
			b.log_events.append(e.duplicate(true))
	for node: int in bets:
		if int(bets[node]["tick"]) < t:
			b.bets[node] = bets[node].duplicate()
	for j in i + 1:
		b.snapshots.append(snapshots[j])
		b.snapshot_ticks.append(snapshot_ticks[j])
	b._log_seen = b.sim.event_log.size()
	if with_twin:
		b._start_twin()
	return b


func _start_twin() -> void:
	twin = Sim.new(_with_dev(build_params(mutator_ids, params_path)), run_seed)
	_twin_mutex.lock()
	_twin_target = sim.tick
	_twin_mutex.unlock()
	if inline_twin:
		_twin_inline = true
		return
	_twin_thread = Thread.new()
	_twin_thread.start(_twin_loop)


# --- bets ------------------------------------------------------------------------------

## Fraction of living cells descended from `node` (ancestor-or-self).
func clade_share(node: int) -> float:
	var n := sim.cells.size()
	if n == 0:
		return 0.0
	var memo := {node: true}
	var count := 0
	for k in n:
		var path := PackedInt64Array()
		var x: int = sim.cells.node[k]
		var hit := false
		while true:
			if memo.has(x):
				hit = memo[x]
				break
			path.append(x)
			x = sim.phylo.parent_of(x) if sim.phylo.index.has(x) else -1
			if x == -1:
				hit = false
				break
		for y in path:
			memo[y] = hit
		if hit:
			count += 1
	return float(count) / float(n)


## Each bet with its final share and payout (§12.1), in naming order.
func bet_results() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var extinct := sim.outcome == Stats.EXTINCTION or sim.cells.size() == 0
	# Naming order: by tick, then node id, packed into one int key (ticks and ids < 2^31).
	var keys := PackedInt64Array()
	for node: int in bets:
		keys.append((int(bets[node]["tick"]) << 32) | node)
	keys.sort()
	for key in keys:
		var node: int = key & 0xFFFFFFFF
		var b: Dictionary = bets[node]
		var final_share := 0.0 if extinct else clade_share(node)
		var payout := 0
		if not extinct and final_share >= BET_THRESHOLD:
			payout = roundi(100.0 * (1.0 - float(b["share"])))
		out.append({"node": node, "name": b["name"], "tick": b["tick"], "share": b["share"],
				"final_share": final_share, "payout": payout})
	return out


func bet_total() -> int:
	var total := 0
	for r in bet_results():
		total += int(r["payout"])
	return total


# --- twin ------------------------------------------------------------------------------

func _twin_loop() -> void:
	while true:
		_twin_mutex.lock()
		var target := _twin_target
		var stop := _twin_stop
		_twin_mutex.unlock()
		if twin.outcome != Stats.RUNNING:
			break
		if twin.tick < target:
			var end := mini(target, twin.tick + 50)
			while twin.tick < end and twin.outcome == Stats.RUNNING:
				twin.step()
			_twin_mutex.lock()
			_twin_tick = twin.tick
			_twin_mutex.unlock()
		elif stop:
			break
		else:
			OS.delay_msec(5)


## Step an inline twin towards the main run's tick for up to `budget_ms` (a no-op for a
## threaded twin). Returns true while it is still behind the main run.
func step_twin(budget_ms: int) -> bool:
	if not _twin_inline:
		return false
	var t0 := Time.get_ticks_msec()
	while twin.tick < _twin_target and twin.outcome == Stats.RUNNING \
			and Time.get_ticks_msec() - t0 < budget_ms:
		twin.step()
	_twin_tick = twin.tick
	if twin.outcome != Stats.RUNNING or (_twin_stop and twin.tick >= _twin_target):
		_twin_inline = false
	return _twin_inline and twin.tick < _twin_target


## True if this session's twin runs inline and needs step_twin() calls.
func twin_is_inline() -> bool:
	return _twin_inline


## Twin progress as [twin tick, target tick].
func twin_progress() -> PackedInt64Array:
	_twin_mutex.lock()
	var out := PackedInt64Array([_twin_tick, _twin_target])
	_twin_mutex.unlock()
	return out


## Ask the twin to stop at the main run's current tick (non-blocking). Call when the run ends.
func request_twin_finish() -> void:
	if _twin_thread == null and not _twin_inline:
		return
	_twin_mutex.lock()
	_twin_target = sim.tick
	_twin_stop = true
	_twin_mutex.unlock()


## True once the twin thread has finished; only then may the UI read `twin`. Non-blocking.
func poll_twin() -> bool:
	if twin == null:
		return false
	if _twin_inline:
		step_twin(0)  # steps nothing; retires a twin that is already done
		return not _twin_inline
	if _twin_thread == null:
		return true
	if _twin_thread.is_alive():
		return false
	_twin_thread.wait_to_finish()
	_twin_thread = null
	return true


## Finish the twin at the main run's current tick and wait for it (blocking; tests and export).
func finish_twin() -> void:
	request_twin_finish()
	while _twin_inline:
		step_twin(1 << 30)
	if _twin_thread != null:
		_twin_thread.wait_to_finish()
		_twin_thread = null


## Stop the twin without waiting for it to catch up (quitting mid-run).
func abandon_twin() -> void:
	_twin_inline = false
	if _twin_thread == null:
		return
	_twin_mutex.lock()
	_twin_target = twin.tick
	_twin_stop = true
	_twin_mutex.unlock()
	_twin_thread.wait_to_finish()
	_twin_thread = null


# --- outputs ---------------------------------------------------------------------------

func luca_info(s: Sim = null) -> Dictionary:
	var src: Sim = s if s != null else sim
	if src.luca_node < 0 or not src.phylo.index.has(src.luca_node):
		return {}
	var ph := src.phylo
	var i: int = ph.index[src.luca_node]
	var traits := {}
	for t in 6:
		traits[NODE_TRAITS[t]] = ph.traits[6 * i + t]
	return {"id": src.luca_node, "gen": ph.gen[i], "birth_tick": ph.birth_tick[i], "traits": traits,
			"L": ph.L[i], "n_func": ph.n_func[i],
			"func_frac": float(ph.n_func[i]) / float(ph.L[i]) if ph.L[i] > 0 else 0.0}


## The save/replay document (ARCHITECTURE §6).
func save_log() -> Dictionary:
	var doc := {"format": 1, "seed": run_seed, "map": map_id, "params_sha256": params.compiled_sha256,
			"mutators": Array(mutator_ids), "events": log_events.duplicate(true)}
	if not dev_overrides.is_empty():
		doc["dev_overrides"] = dev_overrides.duplicate()
	if daily != "":
		doc["daily"] = daily
	return doc


## Rebuild a session from a save document by replaying its events up to `to_tick`
## (-1 = until the run ends). Blocking; see begin_replay/advance_replay for the UI version.
static func replay(doc: Dictionary, to_tick: int = -1, params_path: String = "") -> RefCounted:
	var s: RefCounted = begin_replay(doc, to_tick, params_path, false)
	assert(s != null, replay_error)
	while not s.advance_replay(1 << 30):
		pass
	return s


static var replay_error := ""  # why the last begin_replay returned null

var _replay_by_tick: Dictionary = {}
var _replay_to := -1
var replaying := false


## Start a replay (ARCHITECTURE §6): a fresh session with the save's seed, map, mutators and dev
## overrides; events are re-issued at their own ticks as advance_replay steps. Returns null (and
## sets replay_error) if the save was made with different params or on a map this build lacks.
static func begin_replay(doc: Dictionary, to_tick: int = -1, params_path: String = "",
		with_twin: bool = false) -> RefCounted:
	var ids := PackedStringArray(doc.get("mutators", []))
	var dev: Dictionary = doc.get("dev_overrides", {})
	var map := String(doc.get("map", DEFAULT_MAP))  # saves from before M11 have no map
	if params_path == "" and map_path(map) == "":
		replay_error = "This save uses the map \"%s\", which this version doesn't have." % map
		return null
	var s: RefCounted = load("res://ui/session.gd").new(int(doc["seed"]), ids, with_twin, params_path, dev, map)
	s.daily = String(doc.get("daily", ""))
	var want := String(doc.get("params_sha256", ""))
	if want != "" and want != s.params.compiled_sha256:
		replay_error = "This save was made with different params; replaying it would diverge."
		s.abandon_twin()
		return null
	for e: Dictionary in doc["events"]:
		var t := int(e["t"])
		if not s._replay_by_tick.has(t):
			s._replay_by_tick[t] = []
		s._replay_by_tick[t].append(e)
	s._replay_to = to_tick
	s.replaying = true
	return s


func _reissue(t: int) -> void:
	if not _replay_by_tick.has(t):
		return
	for e: Dictionary in _replay_by_tick[t]:
		var evt := e.duplicate(true)
		evt.erase("t")
		issue(evt)
	_replay_by_tick.erase(t)


## Step the replay for up to `budget_ms`. Returns true when it has reached its target tick (or the
## run ended). Events issued at the target tick itself (queued but not yet applied when the save
## was made) are re-issued too, so they apply on the next step exactly as in the original run.
func advance_replay(budget_ms: int) -> bool:
	if not replaying:
		return true
	var t0 := Time.get_ticks_msec()
	while sim.outcome == Stats.RUNNING and (_replay_to < 0 or sim.tick < _replay_to):
		_reissue(sim.tick)
		step()
		if Time.get_ticks_msec() - t0 >= budget_ms:
			return false
	if sim.outcome == Stats.RUNNING:
		_reissue(sim.tick)
	replaying = false
	_replay_by_tick.clear()
	return true


func summary() -> Dictionary:
	var out := {
		"seed": run_seed,
		"map": map_id,
		"params_sha256": params.compiled_sha256,
		"mutators": Array(mutator_ids),
		"dev_overrides": dev_overrides,
		"outcome": sim.outcome_name(),
		"end_tick": sim.tick,
		"vent_off_tick": vent_off_tick(),
		"luca": luca_info(),
		"final": sim.stats_history[-1] if not sim.stats_history.is_empty() else null,
		"events": sim.event_log,
		"bets": bet_results(),
		"bet_total": bet_total(),
		"twin": twin_summary(),
		"state_hash": sim.state_hash(),
	}
	if daily != "":
		out["daily"] = daily
	if sim.outcome != Stats.RUNNING:
		out["score"] = Score.score(out)
		out["achievements"] = Array(Score.achievements(out))
	return out


## First tick with the vent fully off (SIM_MODEL §2): stage2_end + wane_ticks of this run's params.
func vent_off_tick() -> int:
	return int(params.values["stage2_end"]) + int(params.values["wane_ticks"])


func twin_summary() -> Variant:
	if twin == null or _twin_thread != null or _twin_inline:
		return null
	return {"outcome": twin.outcome_name(), "end_tick": twin.tick, "luca": luca_info(twin),
			"state_hash": twin.state_hash()}


## Write timeseries.csv, tree.nwk, summary.json and events.json (ARCHITECTURE §8) to
## user://runs/<YYYY-MM-DD_HH-MM-SS>_seed<seed>/ (or `dir`). Returns the directory.
func export(dir: String = "") -> String:
	if dir == "":
		var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
		dir = "user://runs/%s_seed%d" % [stamp, run_seed]
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir + "/timeseries.csv", FileAccess.WRITE)
	f.store_line(",".join(Stats.COLUMNS))
	for row: Dictionary in sim.stats_history:
		var cells := PackedStringArray()
		for c in Stats.COLUMNS:
			cells.append(_csv_value(row[c]))
		f.store_line(",".join(cells))
	f.close()
	f = FileAccess.open(dir + "/tree.nwk", FileAccess.WRITE)
	f.store_line(sim.export_newick())
	f.close()
	f = FileAccess.open(dir + "/summary.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(summary(), " ") + "\n")
	f.close()
	f = FileAccess.open(dir + "/events.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(save_log(), " ") + "\n")
	f.close()
	return dir


## The files of an exported run directory as one .zip (for the Web build, which downloads it).
## Built at <dir>.zip next to the directory, then read back.
static func zip_dir(dir: String) -> PackedByteArray:
	var path := dir + ".zip"
	var zip := ZIPPacker.new()
	var err := zip.open(path)
	assert(err == OK, "cannot write " + path)
	var prefix := dir.get_file() + "/"
	var names := DirAccess.get_files_at(dir)
	names.sort()
	for name in names:
		zip.start_file(prefix + name)
		zip.write_file(FileAccess.get_file_as_bytes(dir + "/" + name))
		zip.close_file()
	zip.close()
	return FileAccess.get_file_as_bytes(path)


static func _csv_value(v: Variant) -> String:
	if typeof(v) == TYPE_FLOAT:
		return var_to_str(v)  # shortest round-trip text; for humans and R, not for parity
	return str(v)
