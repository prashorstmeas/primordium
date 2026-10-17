extends SceneTree
## Headless ticks/s benchmark on the full world (ARCHITECTURE §11).
## Shipped params with a bench override that holds ~2,000 cells: n_init = 2000, n_max = 2200 and no
## crowding deaths (d_crowd = 0). The baseline hazard d0 still kills cells, so births (mutation and
## phylogeny work) continue; the per-cell work itself is unchanged.
## Usage: godot --headless --path game -s res://tests/bench.gd [-- --ticks=300 --seed=1]

const Params := preload("res://sim/params.gd")
const Sim := preload("res://sim/sim.gd")
const TARGET := 20.0


func _initialize() -> void:
	var ticks := 300
	var seed_value := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			ticks = int(a.substr(8))
		elif a.begins_with("--seed="):
			seed_value = int(a.substr(7))
	var params: RefCounted = Params.load_file(Params.default_path()).with_values(
			{"n_init": 2000, "n_max": 2200, "d_crowd": 0.0})
	var sim: Sim = Sim.new(params, seed_value)
	var pop0 := sim.cells.size()
	var t0 := Time.get_ticks_usec()
	var min_pop := pop0
	var max_pop := pop0
	var births := 0
	for i in ticks:
		var before: int = sim.next_cell_id
		sim.step()
		births += sim.next_cell_id - before
		min_pop = mini(min_pop, sim.cells.size())
		max_pop = maxi(max_pop, sim.cells.size())
	var secs := (Time.get_ticks_usec() - t0) / 1e6
	var tps := ticks / secs
	print(("bench: %d ticks in %.2f s = %.1f ticks/s (64x64, %d -> %d cells, range %d-%d, %d divisions);"
			+ " target >= %.0f: %s")
			% [ticks, secs, tps, pop0, sim.cells.size(), min_pop, max_pop, births, TARGET,
				"PASS" if tps >= TARGET else "FAIL"])
	quit(0 if tps >= TARGET else 1)
