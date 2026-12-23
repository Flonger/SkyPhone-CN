#!/usr/bin/env python3
"""Prepare hash-pinned Skydive artwork for a personal SkyPhone CN build.

This script is part of SkyPhone CN. The separate artwork is not covered by
the code license. See THIRD_PARTY_NOTICES.md before building or sharing.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from http.client import HTTPException
import os
from pathlib import Path
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
REVISION = "6470130451b2d5246e930a66ccf7bd1a53e8a254"
BASE = "https://raw.githubusercontent.com/anandx/skydive-ios/" + REVISION + "/"
ASSETS = {
    "Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Skydive.png":
        "7a8437c7be7b4bb9026162071d39ee3d444913d2280539a4e9d3bcb097a87599",
    "Examples/CellUseDemo/App.xcassets/LaunchBloom.imageset/bloom.png":
        "693b221fb2cb6cb0a32bb038c4a49e222c87b8e482ef1c6ab6dfe15e5e281732",
    "Examples/CellUseDemo/App.xcassets/LaunchSky.imageset/sky.png":
        "dda950f8dbc5bbf0d4b27656accd44245f127f3a6b2e16276f014a0ef43b6c38",
    "Examples/CellUseDemo/SkydiveHero.png":
        "b41ff7bbc33bb94b4caa99aafee5d7ec8d5473b4af074e6542a4641e258a1797",
    "Examples/SharedBrand/Brand.xcassets/SkydiveIcon.imageset/Icon.png":
        "884ed31e39fe327d77fec43ae4abec4f579a3c2255125f84fbe1b732b72f928c",
    "Examples/SharedBrand/Brand.xcassets/SkydiveMark.imageset/SkydiveMark.svg":
        "f0879b6ac0166e05bf5a84f1a54b76dedce251b200f5efaab95c7dd16a718ed5",
    "Docs/Brand/skydive.webp":
        "32767ed9375631adc484e27d829081009c62a7238d462229a86f2e59fb71d0bf",
}
MAX_BYTES = 2 * 1024 * 1024


def fetch(name):
    for attempt in range(3):
        try:
            with urlopen(BASE + name, timeout=60) as response:
                if response.geturl() != BASE + name:
                    raise ValueError(f"Unexpected redirect: {name}")
                return response.read(MAX_BYTES + 1)
        except (OSError, HTTPException) as exc:
            if attempt == 2 or (isinstance(exc, HTTPError) and exc.code in (401, 403, 404)):
                raise OSError(f"Cannot fetch {name}. Supply a pinned local checkout with --source.") from exc
            time.sleep(2 ** attempt)


def read_local(root, name):
    path = root / name
    if path.resolve() != path or not path.is_file():
        raise ValueError(f"Expected a regular artwork file: {name}")
    with path.open("rb") as stream:
        return stream.read(MAX_BYTES + 1)


def prepare(root, source=None, check=False):
    root = root.resolve(strict=True)
    if source is not None:
        source = source.resolve(strict=True)
        if not source.is_dir():
            raise ValueError("Expected the root directory of the upstream checkout.")

    def load(name):
        path = root / name
        if path.resolve() != path or path.is_symlink():
            raise ValueError(f"Unsafe artwork path: {name}")
        if path.exists() or check:
            data = read_local(root, name)
            if hashlib.sha256(data).hexdigest() != ASSETS[name]:
                raise ValueError(f"Unexpected local artwork: {name}. Move it aside before retrying.")
            return None
        data = read_local(source, name) if source is not None else fetch(name)
        if hashlib.sha256(data).hexdigest() != ASSETS[name]:
            raise ValueError(f"SHA-256 mismatch: {name}. Expected anandx/skydive-ios at {REVISION}.")
        return data

    # Check the entire set first. No writes on a failed download or checksum.
    with ThreadPoolExecutor(max_workers=4) as pool:
        pending = dict(zip(ASSETS, pool.map(load, ASSETS)))
    for name, data in pending.items():
        if data is None:
            continue
        dest = root / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp_path = None
        try:
            with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp:
                tmp_path = Path(tmp.name)
                tmp.write(data)
            tmp_path.chmod(0o644)
            tmp_path.replace(dest)
        finally:
            if tmp_path is not None and tmp_path.exists():
                tmp_path.unlink()
    print(f"Skydive personal artwork: {len(ASSETS)} verified, "
          f"{sum(data is not None for data in pending.values())} installed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=os.environ.get("SKYPHONE_ARTWORK_SOURCE") or None,
                        help="Read only from a local checkout of the pinned version, never the network.")
    parser.add_argument("--check", action="store_true", help="Verify existing assets without writing or downloading.")
    args = parser.parse_args()
    try:
        prepare(ROOT, args.source if not args.check else None, args.check)
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))


if __name__ == "__main__":
    main()
