# Requirements — Primordium MVP

Versions checked October 2026. Pin exactly what is listed; upgrade Godot only on purpose (it's a project-wide decision).

## 1. Summary

| | Choice |
|---|---|
| Dev OS | Windows 11 + WSL2 (Ubuntu 24.04 LTS) |
| Engine | Godot **4.7.x stable**, standard build (not .NET). 4.7.1 is the latest patch at time of writing; 4.8 is still in dev snapshots. **Pinned: 4.7.2** (installed 2026-10-06). |
| Game language | GDScript |
| Reference model | Python 3.12, managed by `uv` |
| Renderer | Compatibility (OpenGL 3.3 / WebGL 2), 2D only |
| Agent | Claude Code, running in WSL |
| MVP build target | Windows 10/11 x64 desktop. Optional: Web, Linux x64. |

## 2. Development hardware

| | Minimum | Recommended | Eric's laptop (Yggdrasil) |
|---|---|---|---|
| CPU | 4-core x86-64 | 8+ cores (sweeps run one seed per core) | i9-14900HX ✅ |
| RAM | 8 GB | 16 GB+ (editor + sweeps + Claude Code) | — check; 16 GB+ is comfortable |
| GPU | Any with OpenGL 3.3 | Any discrete GPU | RTX 4060 Laptop ✅ (not needed for the MVP; reserved for later GPU compute) |
| Storage | 10 GB free SSD | 20 GB free SSD (run outputs, export templates) | ✅ |
| Display | 1280 × 720 | 1920 × 1080 | ✅ |

The MVP doesn't need the GPU for simulation: the authoritative sim runs on the CPU for determinism.

## 3. Development software

| Tool | Version | Where | Purpose |
|---|---|---|---|
| Windows | 11 (current release) | host | WSL2 + WSLg |
| WSL2 + Ubuntu | 24.04 LTS | WSL | everything except optional Windows editor/playtest |
| Git | ≥ 2.40 | WSL | version control |
| GNU Make, unzip, build-essential | Ubuntu defaults | WSL | Makefile, Godot zip |
| Python | 3.12 (Ubuntu 24.04 default) | WSL | reference sim, tools, notebooks |
| uv | latest | WSL | venv + dependency management |
| Python packages | numpy, pandas, matplotlib, pytest, ruff, ipykernel | `sim/.venv` | installed by `make setup` |
| Godot (Linux x86_64) | 4.7.x, same patch everywhere | WSL, on `PATH` as `godot` | headless tests, parity, bench, exports; editor via WSLg |
| Godot export templates | same 4.7.x | WSL | `make export-win` / `export-web` |
| Godot (Windows) | same 4.7.x | Windows (optional) | playtesting exported builds and the fallback editor |
| Claude Code | current | WSL | builds the project from these docs |
| VS Code + extensions | WSL, Python, Jupyter, godot-tools | Windows | editing, notebooks, GDScript LSP |
| R (optional) | ≥ 4.4 with `ape`, `ggtree` (Bioconductor) | WSL | open exported `tree.nwk` |
| GitHub account + `gh` CLI (optional) | — | WSL | remote repo, issues per milestone |

## 4. Where things live (Windows + WSL)

- **Repo:** `~/projects/primordium` on the WSL ext4 filesystem. Claude Code, Python, tests and headless Godot all run there at full speed.
- **Editor:** run the **Linux** Godot editor from WSL (`godot -e --path game`); it opens through WSLg. The Compatibility renderer works well there.
  - Fallback: if WSLg rendering misbehaves, open the project in **Windows** Godot via `\\wsl.localhost\Ubuntu-24.04\home\<you>\projects\primordium\game`. If import or file-watching is unreliable that way, tell Claude Code and we'll adjust the layout. Don't keep two working copies.
- **Playtesting performance:** use the exported Windows `.exe`, not the editor.

## 5. Player-facing requirements (exported game)

| Platform | Requirement | MVP status |
|---|---|---|
| Windows 10/11 64-bit | x86-64 CPU, GPU with OpenGL 3.3, 4 GB RAM, ~200 MB disk | **target** |
| Web | Current desktop Chrome, Edge or Firefox with WebGL 2; single-threaded export (no special server headers), twin runs inline | M8: `make export-web`, `make serve-web`; seed 31 matches Python in headless Chromium; Eric's browser checks pending |
| Linux x86-64 | same as Windows | M9: `make export-linux`; CI runs the exported build on seed 31 against Python (`make check-export`) |
| macOS | needs Apple hardware for signing and notarisation | deferred |
| Mobile | — | out of scope |

## 6. Install checklist (WSL Ubuntu 24.04)

```bash
# Base tools
sudo apt update && sudo apt install -y git make unzip build-essential python3 python3-venv \
     libfontconfig1 libxcursor1 libxinerama1 libxrandr2 libxi6 libgl1
curl -LsSf https://astral.sh/uv/install.sh | sh          # uv

# Godot 4.7.x (check godotengine.org/download for the latest 4.7 patch; use the same one everywhere)
GV=4.7.2
mkdir -p ~/bin ~/opt/godot && cd ~/opt/godot
curl -LO https://github.com/godotengine/godot/releases/download/${GV}-stable/Godot_v${GV}-stable_linux.x86_64.zip
unzip Godot_v${GV}-stable_linux.x86_64.zip
ln -sf ~/opt/godot/Godot_v${GV}-stable_linux.x86_64 ~/bin/godot   # ensure ~/bin is on PATH
# Export templates (needed from M6): `make templates` in the project installs only the release
# templates for Windows, Web and Linux (~80 MB of the 1.3 GB archive) for the Godot on your PATH.

# Project
cd ~/projects && git init primordium   # or clone your repo, then copy these docs in
```

## 7. Verify

```bash
godot --version          # → 4.7.1.stable.official (or your pinned 4.7.x)
python3 --version        # → Python 3.12.x
uv --version
git --version
make --version
```

Then, from the repo root, after M0 exists: `make setup && make params && make test`.
