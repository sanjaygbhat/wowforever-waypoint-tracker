#!/usr/bin/env python3
"""Facts-only fixtures for the Forever world layer, from the pinned cache.

Usage: python3 tools/extract_world_sources.py [--lua lua5.1]

Reads tools/.cache/world/ (tools/fetch_world_sources.py; hashes checked against
tools/fixtures/world/sources.json) and writes tools/fixtures/world/:
  questiedb.tsv    QuestieDB Forever traces + authored fixes, applied over its base
                   (tools/extract_questiedb_forever.lua; the Wowhead-derived delta-base is never read)
  forevercore.tsv  ForeverCore's live-capture creature/gameobject spawns (world positions)
  foreverdb.tsv    ForeverDB.net: vendors/trainers seen in Forever, new quests' givers
Only IDs, names, levels, factions, coordinates and relations are kept: no code, no text
beyond names and quest objective summaries. Downloaded files are read, never run, except
the QuestieDB data tables, which run in an empty Lua sandbox.
"""
import argparse
import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
CACHE = ROOT / "tools/.cache/world"
OUT = ROOT / "tools/fixtures/world"
PINS = OUT / "sources.json"


def verify():
    pins = json.loads(PINS.read_text())
    for source in pins["sources"]:
        for f in source["files"]:
            p = CACHE / source["key"] / f["path"]
            if not p.exists():
                sys.exit(f"missing {p.relative_to(ROOT)}: run tools/fetch_world_sources.py")
            if hashlib.sha256(p.read_bytes()).hexdigest() != f["sha256"]:
                sys.exit(f"hash mismatch {p.relative_to(ROOT)}")
    return pins


def split_values(row):
    vals, cur, quoted, i = [], [], False, 0
    while i < len(row):
        ch = row[i]
        if quoted:
            if ch == "\\" and i + 1 < len(row):
                cur.append(row[i:i + 2])
                i += 2
                continue
            if ch == "'":
                quoted = False
            cur.append(ch)
        elif ch == "'":
            quoted = True
            cur.append(ch)
        elif ch == ",":
            vals.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
        i += 1
    vals.append("".join(cur).strip())
    return vals


INSERT = re.compile(r"INSERT\s+(?:IGNORE\s+)?INTO\s+`(creature|gameobject)`\s*\(([^)]*)\)\s*VALUES\s*", re.I)
DELETE_GUID = re.compile(r"DELETE\s+FROM\s+`(creature|gameobject)`\s+WHERE\s+`guid`\s*(?:IN\s*\(([^)]*)\)|=\s*(\d+)|BETWEEN\s+(\d+)\s+AND\s+(\d+))", re.I)
MAPS = {0, 1, 2991, 2997}


def forevercore(pins):
    src = next(s for s in pins["sources"] if s["key"] == "forevercore")
    spawns = {"creature": {}, "gameobject": {}}
    files = sorted(f["path"] for f in src["files"] if f["path"].endswith(".sql"))
    for rel in files:
        text = (CACHE / "forevercore" / rel).read_text(errors="replace")
        # statements in file order: a later file's delete or insert of a guid wins
        pos = 0
        for m in re.finditer(r"(INSERT\s+(?:IGNORE\s+)?INTO\s+`(?:creature|gameobject)`\s*\([^)]*\)\s*VALUES\s*|DELETE\s+FROM\s+`(?:creature|gameobject)`\s+WHERE\s+`guid`[^;]*;)", text, re.I):
            stmt = m.group(1)
            if stmt.upper().startswith("DELETE"):
                d = DELETE_GUID.match(stmt)
                if not d:
                    sys.exit(f"{rel}: unhandled delete: {stmt[:120]}")
                table = d.group(1).lower()
                if d.group(4):
                    lo, hi = int(d.group(4)), int(d.group(5))
                    for g in [g for g in spawns[table] if lo <= g <= hi]:
                        del spawns[table][g]
                else:
                    for g in re.findall(r"\d+", d.group(2) or d.group(3) or ""):
                        spawns[table].pop(int(g), None)
                continue
            ins = INSERT.match(stmt)
            table, cols = ins.group(1).lower(), [c.strip(" `") for c in ins.group(2).split(",")]
            ix = {c: i for i, c in enumerate(cols)}
            if not all(k in ix for k in ("guid", "id", "map", "position_x", "position_y")):
                continue
            end = text.find(";\n", m.end())
            end = len(text) if end < 0 else end
            body = text[m.end():end]
            for row in re.findall(r"^\s*\((.*)\)\s*,?\s*$", body, re.M):
                v = split_values(row)
                try:
                    mp = int(v[ix["map"]])
                    if mp not in MAPS:
                        continue
                    zone = int(v[ix["zoneId"]]) if "zoneId" in ix and v[ix["zoneId"]].isdigit() else 0
                    spawns[table][int(v[ix["guid"]])] = (int(v[ix["id"]]), mp, float(v[ix["position_x"]]), float(v[ix["position_y"]]), zone, rel.rsplit("/", 1)[-1])
                except (ValueError, IndexError):
                    continue
    rows = []
    for table, kind in (("creature", "N"), ("gameobject", "O")):
        for guid, (entry, mp, x, y, zone, rel) in spawns[table].items():
            rows.append((kind, entry, mp, round(x, 1), round(y, 1), zone, guid, rel))
    rows.sort()
    lines = ["# kind\tentry\tmap\tworld_x\tworld_y\tzone_area\tguid\tfile (ForeverCore live captures; GPL-2.0, facts only)"]
    lines += ["\t".join(str(c) for c in r) for r in rows]
    return lines


def lua_string(s):
    return s.encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8") if "\\" in s else s


def foreverdb():
    head = (CACHE / "foreverdb/Data/NPCs.lua").read_text().splitlines()[0]
    lines = ["# " + head.lstrip("- "), "# kind\tid\tname\ttitle_or_level\tmap\tx\ty\tside_or_giver"]
    npcs = (CACHE / "foreverdb/Data/NPCs.lua").read_text()
    s = r'"((?:[^"\\]|\\.)*)"'
    seen = 0
    for m in re.finditer(r"\[(\d+)\]=\{" + s + "," + s + r",(\d+),(-?[\d.]+),(-?[\d.]+)," + s + r",(\d)\}", npcs):
        i, name, title, mp, x, y, side, flag = m.groups()
        if flag != "1" or mp == "0":
            continue  # Classic places (CMaNGOS) are not taken: only what players saw in Forever
        seen += 1
        lines.append("\t".join(["N", i, lua_string(name), lua_string(title), mp, x, y, side]))
    quests = (CACHE / "foreverdb/Data/Quests.lua").read_text()
    for m in re.finditer(r"\{(\d+)," + s + r",(\d+)," + s + r",(\d+),(-?[\d.]+),(-?[\d.]+)," + s + r"\}", quests):
        i, title, level, zone, mp, x, y, giver = m.groups()
        if mp == "0" or not giver:
            continue
        lines.append("\t".join(["Q", i, lua_string(title), level, mp, x, y, lua_string(giver)]))
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lua", default="lua5.1")
    args = ap.parse_args()
    pins = verify()
    tmp = OUT / "questiedb.tsv.tmp"
    subprocess.run([args.lua, str(ROOT / "tools/extract_questiedb_forever.lua"), str(CACHE / "questiedb"), str(tmp)],
                   check=True, timeout=300)
    q = pins["sources"][0]
    header = f"# QuestieDB {q['commit']} ({q['repo']}), {q['licence']}: traces + authored fixes over its base; facts only\n"
    (OUT / "questiedb.tsv").write_text(header + tmp.read_text())
    tmp.unlink()
    (OUT / "forevercore.tsv").write_text("\n".join(forevercore(pins)) + "\n")
    (OUT / "foreverdb.tsv").write_text("\n".join(foreverdb()) + "\n")
    for name in ("questiedb.tsv", "forevercore.tsv", "foreverdb.tsv"):
        p = OUT / name
        print(name, sum(1 for _ in p.open()) - 1, "rows", p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
