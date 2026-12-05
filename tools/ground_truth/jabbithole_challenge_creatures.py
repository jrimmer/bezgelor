#!/usr/bin/env python3
"""
The units a General challenge with no target counts, from Jabbithole's database (writes
apps/bezgelor_data/priv/data/challenge_creatures_reference.json).

Usage:
    python3 -I tools/ground_truth/jabbithole_challenge_creatures.py JABBITHOLE_SQL [--check]

JABBITHOLE_SQL is the PostgreSQL dump of Jabbithole's database (the "data reloaded" users' copy,
jabbithole-data-reloaded-users-free.sql, about 650 MB); its challenges, challenge_creatures and creatures
tables are read. The client tables (Challenge, ChallengeTier, Creature2 and their names) come from
BEZGELOR_DATA_DIR, the captured spawns from apps/bezgelor_data/priv/data/creature_spawns.json.

A General challenge (challengeTypeEnum 2) with target 0 names nothing to count in the client: "Heal
wounded roan or wounded humans in Crosswind Fields" (Frantic Field Medicine, 112), "Detonate mines and
avoid the blast damage" (Minefield Mayhem, 114). Jabbithole recorded the units its users' challenges
counted (challenge_creatures; a challenge's game_id is its Challenge id), by name and world. A challenge
is written when its first tier has a count and Jabbithole names units for it; each name is matched to the
Creature2 rows of that name (English LocalizedText) that the captures spawn in that world and that have
an activation spell (spell4IdActivate00): the units the player uses. Names with none are listed as
unmatched.

`BezgelorWorld.Challenge` counts the use of these units for that challenge (provenance reference).
"""
import argparse
import collections
import glob
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "apps/bezgelor_data/priv/data"
OUT = DATA / "challenge_creatures_reference.json"
TABLES = ("challenges", "challenge_creatures", "creatures")


def read_dump(path):
    out = {t: [] for t in TABLES}
    table, cols = None, None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if table is None:
                m = re.match(r"COPY (\w+) \((.*)\) FROM stdin;", line)
                if m and m.group(1) in out:
                    table, cols = m.group(1), [c.strip() for c in m.group(2).split(",")]
                continue
            if line.startswith("\\."):
                table = None
                continue
            out[table].append(dict(zip(cols, line.rstrip("\n").split("\t"))))
    return out


def rows(data_dir, name):
    d = json.load(open(os.path.join(data_dir, name)))
    return d if isinstance(d, list) else next(v for v in d.values() if isinstance(v, list))


def build(dump, data_dir):
    texts = json.load(open(os.path.join(data_dir, "texts.json")))
    texts = texts.get("texts", texts)
    creatures = {}
    for f in sorted(glob.glob(os.path.join(data_dir, "creatures_part*.json"))):
        for r in rows(data_dir, os.path.basename(f)):
            creatures[r["ID"]] = r
    by_name = collections.defaultdict(set)
    for cid, r in creatures.items():
        name = texts.get(str(r.get("localizedTextIdName") or 0), "").strip().lower()
        if name:
            by_name[name].add(cid)
    spawned = collections.defaultdict(set)
    for zone in json.load(open(DATA / "creature_spawns.json"))["zone_spawns"]:
        for s in zone["creature_spawns"]:
            spawned[zone["world_id"]].add(s["creature_id"])
    challenges = {r["ID"]: r for r in rows(data_dir, "challenges.json")}
    tiers = {r["ID"]: r for r in rows(data_dir, "challenge_tiers.json")}

    game_id = {c["id"]: int(c["game_id"]) for c in dump["challenges"] if c.get("game_id", "").isdigit()}
    jabbithole = {c["id"]: c for c in dump["creatures"]}
    listed = collections.defaultdict(set)
    for r in dump["challenge_creatures"]:
        if r.get("enabled") == "t" and r["challenge_id"] in game_id and r["creature_id"] in jabbithole:
            listed[game_id[r["challenge_id"]]].add(r["creature_id"])

    out = {}
    for cid in sorted(listed):
        c = challenges.get(cid)
        if not c or c["challengeTypeEnum"] != 2 or c["target"] != 0:
            continue
        if not tiers.get(c["challengeTierId00"], {}).get("count"):
            continue
        found, unmatched = set(), set()
        for jid in listed[cid]:
            j = jabbithole[jid]
            world = int(j["worldid"]) if j.get("worldid", "").isdigit() else None
            ids = {i for i in by_name.get(j["name"].strip().lower(), ())
                   if world is not None and i in spawned[world] and creatures[i].get("spell4IdActivate00")}
            if ids:
                found |= ids
            else:
                unmatched.add(j["name"].strip())
        if found:
            out[str(cid)] = {
                "name": texts.get(str(c["localizedTextIdName"]), ""),
                "progress": texts.get(str(c["localizedTextIdProgress"]), ""),
                "creatures": sorted(found),
                "unmatched": sorted(unmatched),
            }
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dump")
    ap.add_argument("--data-dir", default=os.environ.get("BEZGELOR_DATA_DIR",
                    os.path.expanduser("~/.local/share/bezgelor/data")))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    challenges = build(read_dump(a.dump), a.data_dir)
    doc = {
        "_comment": ("The units Jabbithole's users' General challenges with no target counted, by Challenge id, "
                     "matched to Creature2 by name and world; written by "
                     "tools/ground_truth/jabbithole_challenge_creatures.py from Jabbithole's database (its users' copy), "
                     "read by BezgelorWorld.Challenge. Do not edit."),
        "provenance": "reference",
        "challenges": challenges,
    }
    text = json.dumps(doc, indent=1, ensure_ascii=False) + "\n"
    if a.check:
        if not OUT.exists() or OUT.read_text() != text:
            sys.exit(f"{OUT} is stale: run tools/ground_truth/jabbithole_challenge_creatures.py")
        print(f"{OUT} is current")
        return
    OUT.write_text(text)
    print(f"wrote {OUT}: {len(challenges)} challenges")


if __name__ == "__main__":
    main()
