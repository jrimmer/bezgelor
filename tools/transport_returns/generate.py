#!/usr/bin/env python3
"""The default way back of a one-way ship (owner rule, 2026-12-05: "if we don't have a record of the way back,
default to where it left from"; derived, not remembered).

For each ship of `transport_ships.json` (the ship's unit is captured where the player stands to use it, the
departure), the destination's arrival is checked: when a recorded way back exists there, nothing is added:

  * a ship of the table departs from within 60 m of the destination (its unit is captured there), or
  * a captured unit within 30 m of the destination moves a player (an exit portal, InstancePortal type 2 or 3,
    or an activate spell with a move effect, as tools/objective_teleports/generate.py reads them).

Otherwise the generator adds a return: a clickable unit placed 3 m from the arrival (`designed_scenery.json`,
role "scenery", the unit's position is a designed value), and a ship entry (`transport_ships.json`, provenance
"derived") that takes the player to the departure unit's captured spot, 3 m from it, in the departure unit's
zone. The return unit is one of the Creature2 portal rows that nothing else uses, one per departure, so the
return's destination is the departure alone: a ship entry is keyed by creature, so a row that stands anywhere
else (a capture or a designed spawn) or that the client names a quest object is never taken. The terminal model
goes first, then rows the client names as transportation, then the lowest id. Two returns that share an arrival
stand on opposite sides of it. A return carries `faction` (the departure capital's: Illium 166 Dominion, Thayd 167
Exile) and the server refuses the click to the other faction, so only those who made the trip can undo it.

Regenerating replaces the returns it wrote before (their basis starts with RETURN_TAG); hand-written entries and
recorded ways are left as they are. Needs the client rows (creatures_part*.json, InstancePortal.json,
Spell4Effects.json, world_locations.json) next to the data, as tools/objective_teleports/generate.py does.

    python3 tools/transport_returns/generate.py [--data apps/bezgelor_data/priv/data/] [--client DIR]
"""

import argparse
import glob
import json
import math
import os
import re

RETURN_TAG = "Default way back of a one-way ship"
MOVE_EFFECTS = {0x41, 0x42, 0x6E, 0x7B}
PORTAL_EXITS = {2, 3}
SHIP_LINK_M = 120.0  # a ship departing this close to a destination is the recorded way back there
MOVER_M = 30.0       # a captured mover this close to a destination is a recorded way back there
OFFSET_M = 3.0       # the return unit and the player stand this far from the arrival and the departure
TERMINAL_MODEL = 4285
# The capital a one-way ship departs from belongs to one faction; its return is usable by that faction only
# (owner decision, test sheet A24, 2026-12-05). 22 is Illium (Dominion, 166), 51 is Thayd (Exile, 167).
CAPITAL_FACTION = {22: 166, 51: 167}


def load_list(path):
    doc = json.load(open(path))
    if isinstance(doc, list):
        return doc
    ks = [k for k in doc if k != "_comment"]
    return doc[ks[0]] if len(ks) == 1 else doc


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.normpath(os.path.join(here, "..", ".."))
    ap.add_argument("--data", default=os.path.join(root, "apps/bezgelor_data/priv/data/"))
    ap.add_argument("--client", default=os.path.expanduser("~/.local/share/bezgelor/public-data/"))
    args = ap.parse_args()
    data, client = args.data, args.client

    wl = {r["ID"]: r for r in load_list(os.path.join(client, "world_locations.json"))}
    creatures = {}
    for f in sorted(glob.glob(os.path.join(client, "creatures_part*.json"))):
        for r in json.load(open(f))["creature2"]:
            creatures[r["ID"]] = r
    portal_type = {r["ID"]: r["instancePortalTypeEnum"] for r in load_list(os.path.join(client, "InstancePortal.json"))}
    effects = {}
    for r in load_list(os.path.join(client, "Spell4Effects.json")):
        effects.setdefault(r.get("spellId"), set()).add(r.get("effectType"))

    # Captured units by world: (creature_id, position, area_id). The captures are the repository's own file.
    cap = json.load(open(os.path.join(data, "creature_spawns.json")))
    units = []
    for z in cap["zone_spawns"]:
        for k in ("creature_spawns", "object_spawns"):
            for s in z.get(k, []):
                units.append((z["world_id"], s["creature_id"], tuple(s["position"]), s.get("area_id", 0)))
    captured_ids = {u[1] for u in units}

    scen_path = os.path.join(data, "designed_scenery.json")
    ships_path = os.path.join(data, "transport_ships.json")
    scen = json.load(open(scen_path))
    ships_doc = json.load(open(ships_path))

    # Drop the returns an earlier run wrote; the rest is hand-written and stays.
    def ours(entry):
        basis = str(entry.get("basis", ""))
        return basis.startswith(RETURN_TAG) or basis.startswith("Designed return")

    scen["spawns"] = [s for s in scen["spawns"] if not ours(s)]
    ships = [s for s in ships_doc["ships"] if not ours(s)]

    def dest_of(to):
        if "world_location" in to:
            r = wl[to["world_location"]]
            return r["worldId"], (r["position0"], r["position1"], r["position2"]), r["worldZoneId"]
        return to["world_id"], tuple(to["position"]), to.get("zone_id", 0)

    def departure(cid):
        """The captured unit of a ship: the first captured spawn of its Creature2."""
        for w, c, p, a in units:
            if c == cid:
                return w, p, a
        return None

    def mover(cid):
        c = creatures.get(cid)
        if not c:
            return False
        if c.get("instancePortalId") and portal_type.get(c["instancePortalId"]) in PORTAL_EXITS:
            return True
        return any(effects.get(c.get("spell4IdActivate%02d" % i, 0), set()) & MOVE_EFFECTS for i in range(4))

    def near(a, b, m):
        return a[0] == b[0] and math.dist(a[1], b[1]) <= m

    ship_ids = {s["creature"] for s in ships}
    recorded_back = {}
    oneway = []
    for s in ships:
        d_w, d_p, d_z = dest_of(s["to"])
        dep = departure(s["creature"])
        if dep is None:
            continue
        dest = (d_w, d_p)
        dw_dep, dp_dep = dep[0], dep[1]
        # A recorded way back is a ship that departs near this destination and arrives near this departure.
        has_back = any(
            departure(t["creature"]) is not None
            and near(departure(t["creature"])[:2], dest, SHIP_LINK_M)
            and near(dest_of(t["to"])[:2], (dw_dep, dp_dep), SHIP_LINK_M)
            for t in ships if t["creature"] != s["creature"]
        ) or any(
            near((w, p), dest, MOVER_M) and c not in ship_ids and mover(c) for w, c, p, a in units
        )
        if not has_back:
            oneway.append((s, dep, (d_w, d_p, d_z)))

    # Creature pool: portal rows the captures do not use and no ship has; the terminal model first.
    not_terminals = ("Cinematic", "Attack", "Patrol", "Ikthian")
    quest_object = re.compile(r"\bQ\d{3,}|Quest")
    spawned = set(captured_ids)
    spawned.update(s["creature_id"] for s in scen["spawns"])
    designed_path = os.path.join(data, "designed_spawns.json")
    spawned.update(s["creature_id"] for s in json.load(open(designed_path))["spawns"])
    pool = sorted(
        (c for c, r in creatures.items()
         if (r.get("instancePortalId") or 0) and portal_type.get(r["instancePortalId"]) == 1
         and c not in spawned and c not in ship_ids
         and not quest_object.search(r.get("description") or "")
         and not any(w in (r.get("description") or "") for w in not_terminals)),
        key=lambda c: (creatures[c].get("creature2ModelInfoId") != TERMINAL_MODEL,
                       "Transportation" not in (creatures[c].get("description") or ""), c),
    )
    used_pool = {}
    placed = []
    report = []
    for s, (dw, dp, da), (aw, ap, az) in oneway:
        cid_dep = s["creature"]
        key = (dw, dp)
        if key not in used_pool:
            if not pool:
                report.append(("NO POOL ID", cid_dep))
                continue
            used_pool[key] = pool.pop(0)
        ret = used_pool[key]
        side = OFFSET_M
        if any(near((aw, (ap[0] + side, ap[1], ap[2])), other, 2.0) for other in placed):
            side = -OFFSET_M
        ret_at = (aw, (ap[0] + side, ap[1], ap[2]))
        placed.append(ret_at)
        dep_at = (dw, (dp[0] + OFFSET_M, dp[1], dp[2]))
        scen["spawns"].append({
            "world_id": aw,
            "creature_id": ret,
            "entity_type": 10,
            "position": [round(v, 3) for v in ret_at[1]],
            "rotation": [0.0, 0.0, 0.0],
            "area_id": az,
            "display_info": 24632,
            "faction1": 219,
            "faction2": 219,
            "level": 1,
            "respawn_time_ms": 0,
            "quest_id": 0,
            "role": "scenery",
            "basis": ("%s (2026-12-05): the one-way ship %d arrives here; the unit (Creature2 %d, a client portal "
                      "row the captures do not use) stands 3 m from the arrival and returns the player to the "
                      "departure unit %d's spot. Placement a designed value." % (RETURN_TAG, cid_dep, ret, cid_dep)),
            "provenance": "guess",
        })
        ships.append({
            "creature": ret,
            "faction": CAPITAL_FACTION[dw],
            "to": {"world_id": dw, "zone_id": da, "position": [round(v, 3) for v in dep_at[1]], "yaw": 0.0},
            "provenance": "derived",
            "basis": ("%s (2026-12-05): from the captured unit %d of the departure, 3 m from it (the player's standing "
                      "spot; derived from the captured position of the departure unit, not from a client table)."
                      % (RETURN_TAG, cid_dep)),
        })
        report.append(("RETURN", cid_dep, ret, (aw, [round(x) for x in ap]), (dw, [round(x) for x in dp])))

    scen_out = json.dumps(scen, indent=1, ensure_ascii=False)
    open(scen_path, "w").write(scen_out + "\n")
    ships_doc["ships"] = ships
    open(ships_path, "w").write(json.dumps(ships_doc, indent=1, ensure_ascii=False) + "\n")
    for r in report:
        print(*r)
    print("one-way ships:", len(oneway), "returns written:", sum(1 for r in report if r[0] == "RETURN"))


if __name__ == "__main__":
    main()
