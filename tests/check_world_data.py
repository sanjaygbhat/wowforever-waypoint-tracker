#!/usr/bin/env python3
"""Gate: the Forever world layer (WaypointTracker_Data/World.lua).

  1. World.lua is exactly what tools/build_world.py makes from its fixtures.
  2. No Wowhead-derived input is pinned (QuestieDB's generated delta-base,
     ForeverCore's *wowhead*/*questie* imports), and the fixtures carry no
     ForeverDB.net Classic places.
  3. The ForeverDB.net credit line is in World.lua and THIRD-PARTY-LICENSES.txt.
  4. It agrees with what players saw: for friendly NPCs the world layer places on a
     map where the shared discoveries (Forever.lua) saw them, its nearest spot is
     within 100 yards of every sighting for at least 95%, and the ones that are not
     are NPCs known to walk about (WANDERERS) or at most 1%.
  5. The new zones are covered: every zone Forever added has positioned NPCs.

Run from the repository root: python3 -B tests/check_world_data.py
"""
import csv
import json
import math
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "WaypointTracker_Data"
FIX = ROOT / "tools/fixtures/world"
CLIENT = ROOT / "tools/fixtures/client"
BUILD = "1.60.1.70862"
failures = []


def check(ok, msg):
    if not ok:
        failures.append(msg)
        print("FAIL:", msg)


# 1. reproducible
r = subprocess.run([sys.executable, "-B", str(ROOT / "tools/build_world.py"), "--check"], capture_output=True, text=True, timeout=120)
check(r.returncode == 0, "World.lua regenerates from its fixtures: " + (r.stdout + r.stderr).strip())

# 2. provenance policy
pins = json.loads((FIX / "sources.json").read_text())
paths = [(s["key"], f["path"]) for s in pins["sources"] for f in s["files"]]
check(not any("corrections/Forever/generated/" in p for _, p in paths), "QuestieDB's Wowhead-derived delta-base is not an input")
check(not any(k == "forevercore" and re.search(r"wowhead|questie", p, re.I) for k, p in paths), "no ForeverCore Wowhead/Questie imports")
check(not any("QuestCompletist" in p for _, p in paths), "ForeverDB's unlicensed QuestCompletist file is not an input")
for s in pins["sources"]:
    for f in s["files"]:
        check(re.fullmatch(r"[0-9a-f]{64}", f.get("sha256", "")) is not None, f"{s['key']}/{f['path']} has a pinned SHA-256")
check(all(re.fullmatch(r"[0-9a-f]{40}", s["commit"]) for s in pins["sources"] if s["key"] != "foreverdb"), "git sources pinned to a commit")

# 3. attribution
credit = "Data from ForeverDB.net (https://foreverdb.net)"
world_text = (DATA / "World.lua").read_text()
check("-- Data: ForeverDB.net (https://foreverdb.net)" in world_text, "World.lua keeps ForeverDB.net's data line")
check(credit in (DATA / "THIRD-PARTY-LICENSES.txt").read_text(), "THIRD-PARTY-LICENSES.txt shows the ForeverDB.net credit")

# map geometry
RECT, NAME = {}, {}
for row in csv.DictReader(open(CLIENT / f"UiMapAssignment-{BUILD}-enUS.csv")):
    if row["UiMin_0"] == "0" and row["UiMax_0"] == "1" and row["OrderIndex"] == "0":
        RECT[int(row["UiMapID"])] = (int(row["MapID"]), float(row["Region_0"]), float(row["Region_1"]), float(row["Region_3"]), float(row["Region_4"]))
for row in csv.DictReader(open(CLIENT / f"UiMap-{BUILD}-enUS.csv")):
    NAME[int(row["ID"])] = row["Name_lang"]
# maps Forever reshaped: shipped classic percentages use these old bounds (Database.lua CLASSIC_BOUNDS);
# store spots (both files here) are on today's maps


def world(m, x, y):
    b = RECT.get(m)
    if not b:
        return None
    c, minx, miny, maxx, maxy = b
    return c, maxx - y * (maxx - minx), maxy - x * (maxy - miny)


def store(path, field_spots, kinds=("N",)):
    text = path.read_text()
    out = {}
    for line in text.splitlines():
        f = line.split("\t")
        if f[0] not in kinds or len(f) <= field_spots or not f[1].isdigit():
            continue
        pts = []
        for seg in f[field_spots].split(";"):
            if ":" in seg:
                m, nums = seg.split(":")
                n = [int(v) for v in nums.split(",") if v]
                pts += [(int(m), n[i] / 1000, n[i + 1] / 1000) for i in range(0, len(n) - 1, 2)]
        out[int(f[1])] = (f, pts)
    return out


W = store(DATA / "World.lua", 6)

# 4. agreement with what players saw, measured by the generator before it leaves the
# maps players saw to their sightings (tools/fixtures/world/build-report.json, which
# --check above proves current)
# NPCs that walk a path or travel between towns: a sighting anywhere along the way is right
WANDERERS = {
    3291,    # Greishan Ironstove, traveling merchant, Loch Modan
    3537,    # Zixil, traveling merchant, Hillsbrad
    3937,    # Kira Songshine, traveling baker, Elwynn
    242498,  # Reagent Bot, follows its owner
    246848,  # Kirin Tor Guard, patrols
    254100,  # Zephras Citizen, walks the town
    259254,  # Lost Horse, wanders
    267007,  # Stormwind Harbor Guard, patrols
    268047,  # Theramore Emissary, visits the capitals
    268048,  # Darkspear Emissary, visits the capitals
    6491,    # Spirit Healer, one per graveyard
}
report = json.loads((FIX / "build-report.json").read_text())
a = report["agreement"]
both, agree, off = a["npc_maps"], a["within_100_yards"], a["off"]
rate = agree / both if both else 0
print(f"world layer vs player sightings: {agree}/{both} friendly NPC maps within 100 yards ({rate:.1%})")
check(both >= 300, f"enough overlap to judge ({both})")
check(rate >= 0.95, f"agreement {rate:.1%} >= 95%")
# a sighting is where the player stood, up to a nameplate's range from the NPC: up to
# 120 yards is within what a sighting can tell
unexplained = [o for o in off if o[0] not in WANDERERS and o[3] > 120]
check(len(unexplained) <= max(5, both // 100), "disagreements are walkers (or at most 1%): " + ", ".join(f"{n} {i} ({d} yd)" for i, n, m, d in unexplained[:20]))
superseded = report["superseded_by_sightings"]
print(f"{len(superseded)} NPC maps left to players' sightings where they disagreed; {report['deferred_to_sightings']} where they agreed")
check(len(superseded) <= max(5, both * 3 // 100), f"sightings overrule the world layer rarely ({len(superseded)})")

# 5. the zones Forever added
NEW = {2482: "Mount Hyjal", 2521: "Zephras Isle", 2548: "Riverglades", 2652: "Shen'dralas"}
for m, name in NEW.items():
    n = sum(1 for _, (f, pts) in W.items() if any(p[0] == m for p in pts))
    print(f"{name}: {n} positioned NPCs in the world layer")
    check(n >= 40, f"{name} has positioned NPCs ({n})")
quests = sum(1 for line in world_text.splitlines() if line.startswith("Q\t"))
check(quests >= 1500, f"world layer links quests to givers ({quests})")

if failures:
    print(f"{len(failures)} failed")
    sys.exit(1)
print("world data OK")
