"""Install the Godot export templates the `make export-*` targets need (MILESTONES M9).

The official templates archive (.tpz) is about 1.3 GB. This reads it with HTTP range requests and
extracts only the release templates for Windows x86_64, Linux x86_64 and Web without threads
(about 80 MB), into Godot's per-user templates folder. Stdlib only.

Usage: fetch_templates.py [--godot godot] [--version 4.7.2] [--dest DIR]
"""

import argparse
import io
import os
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

URL = "https://github.com/godotengine/godot/releases/download/{v}-stable/Godot_v{v}-stable_export_templates.tpz"
NEEDED = [
    "version.txt",
    "windows_release_x86_64.exe",
    "linux_release.x86_64",
    "web_nothreads_release.zip",
]


class RangeReader(io.RawIOBase):
    """A seekable read-only file over HTTP range requests, so zipfile reads only what it needs."""

    def __init__(self, url: str):
        self.url = url
        self.pos = 0
        with urllib.request.urlopen(urllib.request.Request(url, method="HEAD")) as r:
            if r.headers.get("Accept-Ranges") != "bytes":
                sys.exit(f"error: {url} does not support range requests")
            self.size = int(r.headers["Content-Length"])
        self.fetched = 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self.pos

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        base = {io.SEEK_SET: 0, io.SEEK_CUR: self.pos, io.SEEK_END: self.size}[whence]
        self.pos = base + offset
        return self.pos

    def readinto(self, buf) -> int:
        n = min(len(buf), self.size - self.pos)
        if n <= 0:
            return 0
        req = urllib.request.Request(self.url, headers={"Range": f"bytes={self.pos}-{self.pos + n - 1}"})
        with urllib.request.urlopen(req) as r:
            data = r.read()
        buf[: len(data)] = data
        self.pos += len(data)
        self.fetched += len(data)
        return len(data)


def godot_version(godot: str) -> str:
    """'4.7.2.stable.official.ed1daf0bf' -> '4.7.2'."""
    out = subprocess.run([godot, "--version"], capture_output=True, text=True, check=True).stdout.strip()
    parts = out.split(".")
    if "stable" not in parts:
        sys.exit(f"error: expected a stable Godot build, got {out!r}")
    return ".".join(parts[: parts.index("stable")])


def default_dest(version: str) -> Path:
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
    return data / "godot" / "export_templates" / f"{version}.stable"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    ap.add_argument("--version", help="Godot version, e.g. 4.7.2 (default: ask --godot)")
    ap.add_argument("--dest", type=Path, help="templates folder (default: Godot's per-user folder)")
    args = ap.parse_args()

    version = args.version or godot_version(args.godot)
    dest = args.dest or default_dest(version)
    missing = [n for n in NEEDED if not (dest / n).is_file()]
    if not missing:
        print(f"templates for {version} already in {dest}")
        return
    reader = RangeReader(URL.format(v=version))
    with zipfile.ZipFile(io.BufferedReader(reader, 1 << 20)) as z:
        dest.mkdir(parents=True, exist_ok=True)
        for name in missing:
            info = z.getinfo("templates/" + name)
            tmp = dest / (name + ".part")
            with z.open(info) as src, open(tmp, "wb") as out:  # zipfile checks the CRC on read
                while chunk := src.read(1 << 20):
                    out.write(chunk)
            if name.startswith("linux_"):
                tmp.chmod(0o755)
            tmp.replace(dest / name)
            print(f"  {name} ({info.file_size / 1e6:.1f} MB)")
    if (dest / "version.txt").read_text().strip() != f"{version}.stable":
        sys.exit(f"error: {dest / 'version.txt'} does not say {version}.stable")
    mb = reader.fetched / 1e6
    print(f"installed {len(missing)} templates for {version} in {dest} ({mb:.0f} MB downloaded)")


if __name__ == "__main__":
    main()
