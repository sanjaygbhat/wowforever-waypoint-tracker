#!/usr/bin/env python3
"""Generate WaypointTracker_Data/World.lua: the Forever world layer.

Usage: python3 tools/build_world.py [--check] [--report OUT.json]

Inputs are local, pinned fixtures only (tools/fixtures/world/, from
tools/extract_world_sources.py) and the pinned client map tables
(tools/fixtures/client/). --check compares instead of writing.

What it is: where NPCs and objects stand in WoW Forever, and who gives, takes and
needs what for its quests, from sources that recorded the game itself:
  1. QuestieDB authored fixes     (QuestieDB's maintainers, by hand)
  2. QuestieDB traces             (QuestieTrace: what players' addons recorded in Forever)
  3. ForeverDB.net "seen" records (what ForeverDB players' addons recorded in Forever)
  4. ForeverCore live captures    (packet captures of the live servers; only on maps the
                                  classic database has nothing for that entry: captures are
                                  a few sessions, not every spawn)
On each map the highest of these that has a position for an entry wins. Where
players' shared discoveries (Forever.lua) place a friendly NPC this layer has at one
or two spots on a map, the sightings win and that map is left out here (the report
lists where they disagreed by over 100 yards). Classic
positions (pfQuest, QuestieDB's converted Era base) are not repeated here: the
addon keeps them only where this layer and players' discoveries say nothing.
Not used, on purpose: QuestieDB's generated delta-base and ForeverCore's
*wowhead*/*questie* imports (Wowhead-derived), ForeverDB's Classic (CMaNGOS)
places and its QuestCompletist file (not licensed for reuse).

The output is a WTL1 store (Learn.lua is the format authority), imported into the
curated store ahead of Curated.lua: its positions replace the classic ones on the
maps they cover; players' discoveries still win over it.
"""
import argparse
import csv
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
FIX = ROOT / "tools/fixtures/world"
CLIENT = ROOT / "tools/fixtures/client"
OUT = ROOT / "WaypointTracker_Data/World.lua"
BUILD = "1.60.1.70862"
MAX_SPOTS = 30  # per map, as Learn.AddSpot keeps
MAX_MAPS = 20  # per entry, as Learn.AddSpot keeps
MAX_LINE_SPOTS = 120  # per entry

# ---------------------------------------------------------------------------
# Map geometry from the client tables
# ---------------------------------------------------------------------------
RECT, AREA2UI, PARENT, MAPTYPE = {}, {}, {}, {}
for r in csv.DictReader(open(CLIENT / f"UiMapAssignment-{BUILD}-enUS.csv")):
    ui = int(r["UiMapID"])
    if r["UiMin_0"] == "0" and r["UiMin_1"] == "0" and r["UiMax_0"] == "1" and r["UiMax_1"] == "1" and r["OrderIndex"] == "0":
        RECT[ui] = (int(r["MapID"]), float(r["Region_0"]), float(r["Region_1"]), float(r["Region_3"]), float(r["Region_4"]))
    a = int(r["AreaID"])
    if a and a not in AREA2UI:
        AREA2UI[a] = ui
for r in csv.DictReader(open(CLIENT / f"UiMap-{BUILD}-enUS.csv")):
    MAPTYPE[int(r["ID"])] = int(r["Type"])
for r in csv.DictReader(open(CLIENT / f"AreaTable-{BUILD}-enUS.csv")):
    PARENT[int(r["ID"])] = int(r["ParentAreaID"] or 0)
ZONES = sorted(m for m in RECT if MAPTYPE.get(m) == 3 and m != 2665)  # 2665: Zephras Isle's twin with no parent


def area_ui(a):
    for _ in range(6):
        if not a:
            return None
        if a in AREA2UI:
            return AREA2UI[a]
        a = PARENT.get(a, 0)
    return None


def to_map(cont, wx, wy, m):
    c, minx, miny, maxx, maxy = RECT[m]
    if c != cont:
        return None
    x, y = (maxy - wy) / (maxy - miny), (maxx - wx) / (maxx - minx)
    return (x, y) if 0 <= x <= 1 and 0 <= y <= 1 else None


def world_to_zone(cont, wx, wy, prefer=()):
    for m in prefer:
        if m in RECT:
            xy = to_map(cont, wx, wy, m)
            if xy:
                return m, xy
    best = None
    for m in ZONES:
        xy = to_map(cont, wx, wy, m)
        if xy:
            c, minx, miny, maxx, maxy = RECT[m]
            size = (maxx - minx) * (maxy - miny)
            if best is None or size < best[0]:
                best = (size, m, xy)
    return (best[1], best[2]) if best else (None, None)


def cell(v):
    """0..1 -> the store's 0..1000 integers."""
    return max(0, min(1000, int(round(v * 1000))))


# ---------------------------------------------------------------------------
# Reading the fixtures
# ---------------------------------------------------------------------------
def rows(name):
    for line in (FIX / name).read_text().splitlines():
        if line and not line.startswith("#"):
            yield line.split("\t")


def percent_spots(text):
    """QuestieDB 'AREA:x,y,...;...' (percent of the area's zone map) -> {uiMap: [(x, y)]}"""
    out = {}
    for seg in (text or "").split(";"):
        if ":" not in seg:
            continue
        area, nums = seg.split(":", 1)
        ui = area_ui(int(area))
        n = [float(v) for v in nums.split(",") if v]
        if not ui or ui not in RECT:
            continue
        for i in range(0, len(n) - 1, 2):
            if 0 <= n[i] <= 100 and 0 <= n[i + 1] <= 100:
                out.setdefault(ui, []).append((n[i] / 100, n[i + 1] / 100))
    return out


def load():
    ent = {"N": {}, "O": {}}  # id -> {"name", "level", "fac", "title", "spots": {source: {map: [(x,y)]}}}
    quests, items = {}, {}

    def entry(kind, i):
        return ent[kind].setdefault(i, {"spots": {}})

    for f in rows("questiedb.tsv"):
        kind, i = f[0], int(f[1])
        if kind in ("N", "O"):
            e = entry(kind, i)
            e["name"] = f[2] or e.get("name")
            if kind == "N":
                e["level"] = f[3] or None
                e["fac"] = f[4] if f[4] in ("A", "H", "AH") else None
                e["title"] = f[5] or None
            if f[6] in ("traces", "fixes"):
                sp = percent_spots(f[7])
                if sp:
                    e["spots"]["questiedb-" + f[6]] = sp
        elif kind == "Q":
            quests[i] = {"title": f[2], "level": f[3], "givers": f[6], "enders": f[7], "needs": f[8], "text": f[9] if len(f) > 9 else ""}
        elif kind == "I":
            items[i] = {"name": f[2], "from": f[3], "sold": f[4] if len(f) > 4 else ""}

    givers = []
    for f in rows("foreverdb.tsv"):
        if f[0] == "N":
            e = entry("N", int(f[1]))
            e.setdefault("name", f[2])
            e["title"] = e.get("title") or f[3] or None
            if not e.get("fac") and f[7] in ("A", "H", "AH"):
                e["fac"] = f[7]
            m, x, y = int(f[4]), float(f[5]) / 100, float(f[6]) / 100
            if m in RECT and 0 <= x <= 1 and 0 <= y <= 1:
                e["spots"].setdefault("foreverdb", {}).setdefault(m, []).append((x, y))
        elif f[0] == "Q":
            givers.append(f)

    # Maps the classic database already places an entry on: the live captures are a few
    # sessions, not every spawn, so there they would thin out a full spawn list
    classic = classic_maps()
    for f in rows("forevercore.tsv"):
        kind, i, cont, wx, wy, zone = f[0], int(f[1]), int(f[2]), float(f[3]), float(f[4]), int(f[5])
        e = entry(kind, i)
        prefer = []
        if zone and area_ui(zone):
            prefer.append(area_ui(zone))
        for src in e["spots"].values():
            prefer.extend(sorted(src))
        m, xy = world_to_zone(cont, wx, wy, prefer)
        if m and m not in classic[kind].get(i, ()):
            e["spots"].setdefault("forevercore", {}).setdefault(m, []).append(xy)
    return ent, quests, items, givers


def classic_maps():
    """{"N"/"O": {id: {uiMap}}} of the shipped classic database (WaypointTracker_Data/Data.lua)."""
    import re
    text = (ROOT / "WaypointTracker_Data/Data.lua").read_text()
    out = {"N": {}, "O": {}}
    for kind, name, col in (("N", "units", 4), ("O", "objects", 2)):
        block = re.search(r"\b" + name + r" = \[==\[\n(.*?)\]==\]", text, re.S).group(1)
        for line in block.splitlines():
            f = line.split("\t")
            if len(f) > col and f[col]:
                maps = {area_ui(int(seg.split(":")[0])) for seg in f[col].split(";") if ":" in seg}
                out[kind][int(f[0])] = {m for m in maps if m}
    return out


def sightings():
    """Friendly NPCs' spots in the shared discoveries: {id: {uiMap: [(x, y)]}} (0..1000)."""
    import re
    text = (ROOT / "WaypointTracker_Data/Forever.lua").read_text()
    out = {}
    for line in text.splitlines():
        f = line.split("\t")
        if f[0] != "N" or len(f) < 7 or not f[1].isdigit() or f[3] != "0":
            continue
        for seg in f[6].split(";"):
            if ":" in seg:
                m, nums = seg.split(":")
                n = [int(v) for v in nums.split(",") if v]
                out.setdefault(int(f[1]), {}).setdefault(int(m), []).extend((n[k], n[k + 1]) for k in range(0, len(n) - 1, 2))
    return out


def yards(m, a, b):
    c, minx, miny, maxx, maxy = RECT[m]
    return (((a[0] - b[0]) / 1000 * (maxy - miny)) ** 2 + ((a[1] - b[1]) / 1000 * (maxx - minx)) ** 2) ** 0.5


PRIORITY = ("questiedb-fixes", "questiedb-traces", "foreverdb", "forevercore")


def resolve(e):
    """On each map, the highest-priority source's spots, deduplicated to 1% cells and spread out."""
    out, src_of = {}, {}
    for src in PRIORITY:
        for m, pts in sorted(e["spots"].get(src, {}).items()):
            if m in out:
                continue
            seen, cells = set(), []
            for x, y in pts:
                k = (cell(x) // 10, cell(y) // 10)  # Learn.AddSpot's 1% cells
                if k not in seen:
                    seen.add(k)
                    cells.append((cell(x), cell(y)))
            out[m], src_of[m] = cells, src
    # Learn.AddSpot keeps 20 maps; and a line stays short (at most MAX_LINE_SPOTS spots in
    # all): the loader reads a share of the store each frame by length
    keep = sorted(out, key=lambda m: (PRIORITY.index(src_of[m]), -len(out[m]), m))[:MAX_MAPS]
    out = {m: out[m] for m in keep}
    src_of = {m: src_of[m] for m in keep}
    per_map = max(5, min(MAX_SPOTS, MAX_LINE_SPOTS // max(1, len(out))))
    for m in out:
        out[m] = spread(out[m], per_map)
    return out, src_of


def spread(cells, n):
    """At most n spots that cover the whole spawn area (farthest-point sampling), in source order."""
    if len(cells) <= n:
        return cells
    chosen = [0]
    gap = [((x - cells[0][0]) ** 2 + (y - cells[0][1]) ** 2) for x, y in cells]
    while len(chosen) < n:
        i = max(range(len(cells)), key=lambda j: (gap[j], -j))
        chosen.append(i)
        cx, cy = cells[i]
        gap = [min(g, (x - cx) ** 2 + (y - cy) ** 2) for g, (x, y) in zip(gap, cells)]
    return [cells[i] for i in sorted(chosen)]


def spots_text(sp):
    return ";".join(f"{m}:" + ",".join(f"{x},{y}" for x, y in pts) for m, pts in sorted(sp.items()))


def clean(s):
    return (s or "").replace("\t", " ").replace("\r", " ").replace("\n", " ").replace("]==]", "] ==]").strip()


def build():
    ent, quests, items, givers = load()
    report = {"N": 0, "O": 0, "Q": 0, "I": 0, "by_source": {}, "giver_names_resolved": 0, "giver_names_unresolved": 0}
    resolved = {"N": {}, "O": {}}
    for kind in ("N", "O"):
        for i, e in ent[kind].items():
            sp, src_of = resolve(e)
            if sp:
                resolved[kind][i] = (e, sp)
                for s in src_of.values():
                    report["by_source"][s] = report["by_source"].get(s, 0) + 1

    # What players saw wins: where the shared discoveries (Forever.lua) place a friendly
    # NPC that this layer has at one or two spots on a map, this layer leaves that map to
    # the sightings (no second pin a few yards off); the report lists where they disagreed
    # by over 100 yards
    report["superseded_by_sightings"], report["deferred_to_sightings"] = [], 0
    seen = sightings()
    report["agreement"] = {"npc_maps": 0, "within_100_yards": 0, "off": []}
    for i, (e, sp) in list(resolved["N"].items()):
        for m, spots in seen.get(i, {}).items():
            mine = sp.get(m)
            if not mine:
                continue
            # how well the layer, as generated, matches where players saw the NPC
            worst = max(min(yards(m, p, q) for q in mine) for p in spots)
            report["agreement"]["npc_maps"] += 1
            if worst <= 100:
                report["agreement"]["within_100_yards"] += 1
            else:
                report["agreement"]["off"].append([i, e.get("name") or "", m, round(worst)])
            if len(mine) > 2:
                continue
            far = all(min(yards(m, p, q) for q in mine) > 100 for p in spots)
            del sp[m]  # agreeing or not, the sightings already place it there
            if far:
                report["superseded_by_sightings"].append([i, e.get("name") or "", m])
            else:
                report["deferred_to_sightings"] += 1
        if not sp:
            del resolved["N"][i]

    # New quests whose giver only ForeverDB players recorded, by name: the NPC of that
    # name, if exactly one is known, gives it
    by_name = {}
    for i, e in ent["N"].items():
        if e.get("name"):
            by_name.setdefault(e["name"].lower(), set()).add(i)
    for f in givers:
        qid, title, level, m, x, y, giver = int(f[1]), f[2], f[3], int(f[4]), float(f[5]) / 100, float(f[6]) / 100, f[7]
        q = quests.setdefault(qid, {"title": title, "level": level, "givers": "", "enders": "", "needs": "", "text": ""})
        if q["givers"]:
            continue
        ids = by_name.get(giver.lower(), set())
        if len(ids) != 1:
            report["giver_names_unresolved"] += 1
            continue
        (nid,) = ids
        q["givers"] = f"U{nid}"
        report["giver_names_resolved"] += 1

    lines = ["WTL1\tworld\t1"]
    for i in sorted(resolved["N"]):
        e, sp = resolved["N"][i]
        lines.append("\t".join(["N", str(i), clean(e.get("name")), "", e.get("level") or "", "", spots_text(sp),
                                e.get("fac") or "", clean(e.get("title"))]).rstrip("\t"))
        report["N"] += 1
    for i in sorted(resolved["O"]):
        e, sp = resolved["O"][i]
        lines.append("\t".join(["O", str(i), clean(e.get("name")), spots_text(sp)]))
        report["O"] += 1
    for i in sorted(quests):
        q = quests[i]
        giver = ",".join(r for r in q["givers"].split(",") if r[:1] in ("U", "O"))
        ender = ",".join(r for r in q["enders"].split(",") if r[:1] in ("U", "O"))
        if not (giver or ender or q["needs"]):
            continue
        lines.append("\t".join(["Q", str(i), clean(q["title"]), q["level"] or "", giver, ender, "", clean(q["text"])[:1000], "",
                                q["needs"]]).rstrip("\t"))
        report["Q"] += 1
    for i in sorted(items):
        it = items[i]
        if not (it["from"] or it["sold"]):
            continue
        lines.append("\t".join(["I", str(i), clean(it["name"]), it["from"], it["sold"]]).rstrip("\t"))
        report["I"] += 1

    pins = json.loads((FIX / "sources.json").read_text())
    head = [
        "-- Generated by tools/build_world.py from tools/fixtures/world/. Do not edit.",
        "-- WoW Forever's world: where NPCs and objects stand and who gives, takes and needs what for",
        "-- its quests, recorded in the game. Facts only; sources and licences: THIRD-PARTY-LICENSES.txt.",
    ]
    for s in pins["sources"]:
        head.append(f"-- {s['name']} ({s['repo']}), {s['commit']}: {s['licence']}")
    head.append("-- Data: ForeverDB.net (https://foreverdb.net), build 1.60.1.71139. Reuse requires this credit: see THIRD-PARTY-LICENSES.txt (GPL-3.0 section 7(b)).")
    body = "\n".join(lines)
    assert "]==]" not in body
    text = "\n".join(head) + "\nWaypointTrackerData = WaypointTrackerData or {}\nWaypointTrackerData.foreverWorld = [==[\n" + body + "\n]==]\n"
    return text, report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--report")
    args = ap.parse_args()
    text, report = build()
    report_text = json.dumps(report, indent=1, sort_keys=True) + "\n"
    if args.report:
        pathlib.Path(args.report).write_text(report_text)
    if args.check:
        if (FIX / "build-report.json").read_text() != report_text:
            sys.exit("tools/fixtures/world/build-report.json is out of date: rerun tools/build_world.py")
    else:
        (FIX / "build-report.json").write_text(report_text)
    if args.check:
        if not OUT.exists() or OUT.read_text() != text:
            sys.exit("World.lua is not what tools/build_world.py generates from the fixtures")
        print("World.lua matches its fixtures")
        return
    OUT.write_text(text)
    print(json.dumps({k: v for k, v in report.items() if not isinstance(v, list)}, sort_keys=True),
          len(report["superseded_by_sightings"]), "superseded by sightings")


if __name__ == "__main__":
    main()
