extends RefCounted
## Full-state snapshots for rewind (MILESTONES M7). Captures everything that shapes the future of a
## Sim, not just what state_bytes hashes: fields, cells, RNG, phylogeny (ids, parents, names drive
## later MRCAs and Newick), counters, cooldowns, stress zones, stats history, event log and any
## scheduled events. var_to_bytes keeps binary64 floats and packed arrays exact; zstd-compressed.
## Not a model change: Python needs no counterpart, and parity is unaffected.

const FORMAT := 1


static func capture(sim: RefCounted) -> PackedByteArray:
	var c: RefCounted = sim.cells
	var ph: RefCounted = sim.phylo
	var doc := {
		"format": FORMAT,
		"tick": sim.tick,
		"fields": sim.world.F.duplicate(true),
		"zones": sim.world.zones.duplicate(true),
		"cells": [c.cell_id, c.node, c.x, c.y, c.L, c.loci, c.gen, c.shelter_until,
				c.energy, c.mass, c.p, c.q, c.h, c.r, c.s, c.m],
		"rng": sim.rng.get_state(),
		"phylo": [ph.ids, ph.parent, ph.birth_tick, ph.gen, ph.traits, ph.L, ph.n_func,
				ph.names.duplicate(), ph.next_id],
		"counters": [sim.next_cell_id, sim.outcome, sim.luca_node, sim.streak_start, sim.err_cat_count,
				sim.births_since_check, sim.deaths_since_check],
		"cooldown_ready": sim.cooldown_ready.duplicate(),
		"stats_history": sim.stats_history.duplicate(true),
		"event_log": sim.event_log.duplicate(true),
		"scheduled": sim._scheduled.duplicate(true),
	}
	var raw := var_to_bytes(doc)
	var out := PackedByteArray()
	out.resize(8)
	out.encode_s64(0, raw.size())  # decompress needs the original size
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## Tick a snapshot was taken at, without restoring it.
static func tick_of(snap: PackedByteArray) -> int:
	return int(_decode(snap)["tick"])


static func _decode(snap: PackedByteArray) -> Dictionary:
	var size := snap.decode_s64(0)
	var doc: Variant = bytes_to_var(snap.slice(8).decompress(size, FileAccess.COMPRESSION_ZSTD))
	assert(doc is Dictionary and int(doc["format"]) == FORMAT, "bad snapshot")
	return doc


## A new Sim (same params and seed as the original) in exactly the snapshot's state.
static func restore(params: RefCounted, run_seed: int, snap: PackedByteArray) -> RefCounted:
	var doc := _decode(snap)
	var sim: RefCounted = load("res://sim/sim.gd").new(params, run_seed)
	sim.tick = int(doc["tick"])
	var f: Array = doc["fields"]
	for k in 5:
		sim.world.F[k] = (f[k] as PackedFloat64Array).duplicate()
	sim.world.zones.assign(doc["zones"])
	var cols: Array = doc["cells"]
	var c: RefCounted = sim.cells
	c.cell_id = cols[0]
	c.node = cols[1]
	c.x = cols[2]
	c.y = cols[3]
	c.L = cols[4]
	c.loci = cols[5]
	c.gen = cols[6]
	c.shelter_until = cols[7]
	c.energy = cols[8]
	c.mass = cols[9]
	c.p = cols[10]
	c.q = cols[11]
	c.h = cols[12]
	c.r = cols[13]
	c.s = cols[14]
	c.m = cols[15]
	sim.rng.set_state(doc["rng"])
	var pa: Array = doc["phylo"]
	var ph: RefCounted = sim.phylo
	ph.ids = pa[0]
	ph.parent = pa[1]
	ph.birth_tick = pa[2]
	ph.gen = pa[3]
	ph.traits = pa[4]
	ph.L = pa[5]
	ph.n_func = pa[6]
	ph.names = pa[7]
	ph.next_id = int(pa[8])
	ph.index.clear()
	for i in ph.ids.size():
		ph.index[ph.ids[i]] = i
	var ct: Array = doc["counters"]
	sim.next_cell_id = int(ct[0])
	sim.outcome = int(ct[1])
	sim.luca_node = int(ct[2])
	sim.streak_start = int(ct[3])
	sim.err_cat_count = int(ct[4])
	sim.births_since_check = int(ct[5])
	sim.deaths_since_check = int(ct[6])
	sim.cooldown_ready = doc["cooldown_ready"]
	sim.stats_history.assign(doc["stats_history"])
	sim.event_log.assign(doc["event_log"])
	sim._scheduled = doc["scheduled"]
	return sim
