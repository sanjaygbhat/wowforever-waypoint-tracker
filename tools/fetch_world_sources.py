#!/usr/bin/env python3
"""Download the pinned inputs of the Forever world layer into tools/.cache/world/.

Usage: python3 tools/fetch_world_sources.py [--record]

Every file is listed in tools/fixtures/world/sources.json with its URL and SHA-256;
a download that does not match is rejected. --record (re)writes the hashes of what
was downloaded, for a deliberate re-pin (then rerun extract_world_sources.py and
build_world.py, and review the diff and the gates; docs/data-audit.md).

Nothing else downloads: extraction and generation read only local files.
"""
import argparse
import hashlib
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
PINS = ROOT / "tools/fixtures/world/sources.json"
CACHE = ROOT / "tools/.cache/world"


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--record", action="store_true", help="write the hashes of the downloaded files")
    args = ap.parse_args()
    pins = json.loads(PINS.read_text())
    bad = 0
    for source in pins["sources"]:
        for f in source["files"]:
            dest = CACHE / source["key"] / f["path"]
            dest.parent.mkdir(parents=True, exist_ok=True)
            req = urllib.request.Request(f["url"], headers={"User-Agent": "WaypointTracker-data-build"})
            with urllib.request.urlopen(req, timeout=120) as r:
                data = r.read()
            digest = sha256(data)
            if args.record:
                f["sha256"], f["bytes"] = digest, len(data)
            elif digest != f.get("sha256"):
                print(f"MISMATCH {source['key']}/{f['path']}: {digest} != {f.get('sha256')}", file=sys.stderr)
                bad += 1
                continue
            dest.write_bytes(data)
    if args.record:
        PINS.write_text(json.dumps(pins, indent=1, ensure_ascii=False) + "\n")
    if bad:
        sys.exit(1)
    print(f"fetched into {CACHE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
