extends "res://tests/base_test.gd"

const SIM_MODULES := ["rng", "params", "world", "cells", "metabolism", "mutation",
		"phylogeny", "events", "stats", "state", "sim"]


func test_sim_modules_load() -> void:
	for m in SIM_MODULES:
		var s: GDScript = load("res://sim/%s.gd" % m)
		check(s != null and s.can_instantiate(), "res://sim/%s.gd does not load" % m)


func test_compiled_params_match_source() -> void:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/params.compiled.json"))
	if not check(doc is Dictionary, "params.compiled.json missing or invalid; run make params"):
		return
	check_eq(int(doc["format"]), 1, "compiled format")
	check_eq(String(doc["source_sha256"]), FileAccess.get_sha256("res://data/params.json"),
			"params.compiled.json is stale; run make params.")
