import importlib

MODULES = [
    "rng", "params", "world", "cells", "metabolism", "mutation",
    "phylogeny", "events", "stats", "state", "sim", "cli",
]


def test_modules_import():
    for name in MODULES:
        importlib.import_module(f"primordium_sim.{name}")
