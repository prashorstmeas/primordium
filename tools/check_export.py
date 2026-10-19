"""Run an exported desktop build headless to a run's end and compare it with the Python reference
(MILESTONES M9).

The build is launched with --quit-on-end, so it plays the seed at Max speed with no player events
and prints "primordium: <OUTCOME> at tick <T>, state hash <H>; ..." (ui/main.gd). Outcome, end tick
and final state_hash must equal the reference summary.json written by `primordium run`.

Usage: check_export.py BINARY SUMMARY_JSON [--seed N] [-- extra game args, e.g. --twin=inline]
"""

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

LINE = re.compile(r"^primordium: (\w+) at tick (\d+), state hash ([0-9a-f]{64});", re.MULTILINE)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("binary", type=Path)
    ap.add_argument("summary", type=Path, help="summary.json from `primordium run` for the same seed")
    ap.add_argument("--seed", type=int, default=31)
    ap.add_argument("--timeout", type=int, default=900, help="seconds")
    # Game arguments follow "--". Split them off by hand: Python 3.12's argparse rejects "-- x" once
    # the positionals are filled, where 3.13 accepts it.
    argv, extra = sys.argv[1:], []
    if "--" in argv:
        i = argv.index("--")
        argv, extra = argv[:i], argv[i + 1 :]
    args = ap.parse_args(argv)

    ref = json.loads(args.summary.read_text())
    if ref["seed"] != args.seed:
        sys.exit(f"error: {args.summary} is for seed {ref['seed']}, not {args.seed}")
    cmd = [str(args.binary), "--headless", "--", f"--seed={args.seed}", "--autostart", "--speed=4",
           "--quit-on-end", *extra]
    t0 = time.monotonic()
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=args.timeout)
    secs = time.monotonic() - t0
    m = LINE.search(proc.stdout)
    if proc.returncode != 0 or m is None:
        sys.stdout.write(proc.stdout[-4000:])
        sys.stderr.write(proc.stderr[-4000:])
        sys.exit(f"error: {' '.join(cmd)} exited {proc.returncode} without a result line")
    got = {"outcome": m[1], "end_tick": int(m[2]), "state_hash": m[3]}
    want = {k: ref[k] for k in got}
    label = " ".join(extra) or "default"
    if got != want:
        sys.exit(f"MISMATCH ({label}): export {got} vs Python {want}")
    print(f"ok ({label}, {secs:.0f} s): {got['outcome']} at tick {got['end_tick']}, "
          f"state hash {got['state_hash'][:12]}… matches Python")


if __name__ == "__main__":
    main()
