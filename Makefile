# Primordium — every command for development. See CLAUDE.md.
GODOT ?= godot
UV    ?= uv
SEED  ?= 1
SEEDS ?= 1:50
JOBS  ?= 8
PORT  ?= 8060
CHECK_SEED ?= 31

PY       := cd sim && $(UV) run --frozen
GD_TESTS := $(GODOT) --headless --path game -s res://tests/run_tests.gd
CHECK    := python3 tools/check_export.py build/linux/Primordium.x86_64 runs/seed$(CHECK_SEED)/summary.json \
            --seed $(CHECK_SEED)

.PHONY: setup params test test-py test-godot golden parity run sweep bench export-win export-web export-linux check-export serve-web templates lint \
        check-godot godot-import

setup:
	cd sim && $(UV) sync --frozen

params:
	$(PY) python ../tools/build_params.py

test: test-py test-godot

test-py:
	$(PY) pytest -q

check-godot:
	@v=$$($(GODOT) --headless --version 2>/dev/null | tail -n 1); \
	case "$$v" in \
	  4.7.*) ;; \
	  *) echo "error: Primordium needs Godot 4.7.x, but '$(GODOT) --version' reported '$$v'." >&2; \
	     echo "       Install it (docs/REQUIREMENTS.md §6) or run make with GODOT=/path/to/godot-4.7." >&2; \
	     exit 1;; \
	esac

# Headless import so a clean clone has .godot/ before scripts run.
godot-import: check-godot
	@$(GODOT) --headless --path game --import >/dev/null 2>&1 || \
	  { echo "error: Godot import failed (run '$(GODOT) --headless --path game --import' to see why)" >&2; exit 1; }

test-godot: godot-import
	$(GD_TESTS)

golden:
	$(PY) python ../tools/make_golden.py

parity: godot-import
	$(GD_TESTS) -- --only=rng,parity

run:
	$(PY) primordium run --seed $(SEED) --out ../runs/seed$(SEED)

sweep:
	$(PY) primordium sweep --seeds $(SEEDS) --jobs $(JOBS) --out ../runs/sweep

bench: godot-import
	$(GODOT) --headless --path game -s res://tests/bench.gd

export-win: godot-import
	mkdir -p build/windows
	$(GODOT) --headless --path game --export-release "Windows Desktop" $(CURDIR)/build/windows/Primordium.exe
	chmod +x build/windows/Primordium.exe  # so WSL interop can launch it

export-web: godot-import
	mkdir -p build/web
	$(GODOT) --headless --path game --export-release "Web" $(CURDIR)/build/web/index.html

export-linux: godot-import
	mkdir -p build/linux
	$(GODOT) --headless --path game --export-release "Linux" $(CURDIR)/build/linux/Primordium.x86_64

# Exported Linux build vs the Python reference, with the threaded and the inline (Web) twin
# (run in parallel; each is one game process).
check-export: export-linux
	$(MAKE) run SEED=$(CHECK_SEED)
	$(CHECK) & pid=$$!; $(CHECK) -- --twin=inline || st=1; wait $$pid || st=1; exit $${st:-0}

# Release export templates for the three presets, fetched by range requests (~80 MB, not 1.3 GB).
templates:
	python3 tools/fetch_templates.py --godot $(GODOT)

# Single-threaded Web export: no cross-origin isolation headers needed, so any static server works.
serve-web:
	@test -f build/web/index.html || { echo "error: run 'make export-web' first" >&2; exit 1; }
	python3 -m http.server $(PORT) --bind 127.0.0.1 --directory build/web

lint:
	$(PY) ruff check src tests ../tools
