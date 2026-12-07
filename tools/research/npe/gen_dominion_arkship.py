"""Generate the Dominion arkship tutorial (the Destiny, world 1634) instance data (bezgelor.instance.v2 plus a
`tutorial` block, variant "arkship") from the client tables, as gen_arkship.py does for the Exile one. No spawn
capture of this map exists: every spawn stands on the map's own WorldLocation2 anchors (givers and receivers on
their quest's receiver location, objects on their objective's marker, enemies inside their objective's area),
labelled derived when the anchor names the spot and guess otherwise. docs/dungeons/dominion-arkship.md explains.

    RESEARCH_CACHE=<dir with tbl.pkl> python3 tools/research/npe/gen_dominion_arkship.py
"""
import json, math, os, sys
import os as _os
import sys as _sys
_sys.path.insert(0, _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), '../..', 'provenance'))
from canon import canonicalise  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from gen_npe import WL, loc, spawn, DESTINATIONS  # noqa: E402
from gen_arkship import ring  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
OUT = os.path.join(ROOT, 'apps/bezgelor_data/priv/data/instances/dominion-arkship.json')

LOCATIONS = {
    'cap_start': loc(50231, 'Cryo Awakening Protocol start', 'guess',
                     'WorldLocation2 50231 (with 50637/50638 on the same spot) at the far end of zone 4844: the zone\'s anchors '
                     'line up from it to Noelia (50629) and the final platform (50639)'),
    'cryo_recovery': loc(25751, 'Cryo-Recovery (awake)', 'guess',
                         'WorldLocation2 25751, the Cryo-Recovery location link of Rise and Shine\'s objectives'),
    'mondo_lab': loc(25752, 'Mondo\'s Lab, off the tram', 'guess',
                     'WorldLocation2 25752, the Mondo\'s Lab location link (Moving Targets objectives), beside Mondo Zax (25217)'),
    'brf': loc(25756, 'Behavioral Research Facility, the teleporter from Mondo\'s Lab', 'guess',
               'WorldLocation2 25756, the Behavioral Research Facility link, beside Kezrek (25529)'),
    'main_bridge': loc(25220, 'Main Bridge, the teleporter from the Facility', 'guess',
                       'WorldLocation2 25220 on the Main Bridge (zone 3021), 5 units from Axis Pheydra\'s prisoner turn-in (50384)'),
    'departures': loc(40664, 'Departures Terminal B, the teleporter from the bridge', 'guess',
                      'WorldLocation2 40664, the only anchor of Departures Terminal B\'s zone 2994'),
}


def barrier_at(z):
    """A point of the protocol's corridor (x 4088.3) at `z`, its height interpolated between the anchors."""
    pts = sorted((WL[w]['position2'], WL[w]['position1']) for w in (50231, 50620, 50626, 50627, 50629, 50635))
    for (z0, y0), (z1, y1) in zip(pts, pts[1:]):
        if z0 <= z <= z1:
            return [4088.3, round(y0 + (y1 - y0) * (z - z0) / (z1 - z0), 2), z]
    return [4088.3, WL[50629]['position1'], z]


# The Cryo Awakening Protocol (zone 4844), the Dominion copy of the Exile one: same Noelia lines and barrier
# (gen_arkship.PROTOCOL), the corridor runs towards -z.
PROTOCOL = {
    'quest': 10108, 'guide': 47431, 'barrier': 71080, 'hint': 71142, 'voice_range': 200.0,
    'arrival': [[696988, 7800], [696989, 12000], [687312, 9000]],
    'steps': [
        {'wl': 50620, 'radius': 4.0, 'lines': [[687579, 5700], [687580, 7200]], 'opens': 0, 'basis': 'the scanner (50620)'},
        {'wl': 50626, 'radius': max(WL[50626]['radius'], 4.0), 'lines': [[687581, 4800], [687584, 9700]], 'opens': 1,
         'basis': 'the rings (50626)'},
        {'wl': 50627, 'radius': 4.0, 'lines': [[687585, 4600]], 'opens': 2, 'shows': [71227], 'basis': 'the display (50627), before Noelia (50629)'},
    ],
    'quest_lines': {'accepted': [[700492, 4800], [700491, 9700]], 'achieved': [[687586, 4300]],
                    'completed': [[700495, 5200], [687587, 7400], [687588, 6800]]},
    'completed_opens': 3,
    'exit': {'wl': 50639, 'radius': 6.0, 'lines': [[700554, 5800], [700555, 9800]], 'to': 'cryo_recovery',
             'basis': 'the tall final platform (50639)'},
    'barriers': [barrier_at(z) for z in (-55.0, -100.0, -133.0, -175.0)],
    'line_basis': 'each line is [LocalizedText id, ms]: its text length at 70 ms a character, 3 s at least (design)',
    'label': 'guess',
}

# The Protocol's own units (Creature2 "Pre-Tutorial - ..."): the scanner on its step's anchor, the objective rings on
# the rings' anchor area (three, up the steps: places guessed), the display with its base and beam on its anchor, a
# hint arrow on each step (removed when the step is done). The Nexus hologram appears over the display once it is
# reached (the protocol's step `shows`).
PROTOCOL_UNITS = (
    [spawn('pt_scanner', 'Pre-Tutorial - Scanner', 71215, 50620, 'derived', 'Objective 1 "walk into the scanner" (WorldLocation2 50620)', role='object'),
     spawn('pt_display', 'Pre-Tutorial - Display', 70991, 50627, 'derived', 'Objective 3 "activate the display ahead" (WorldLocation2 50627)', role='object'),
     spawn('pt_display_base', 'Pre-Tutorial - Activate Object Base', 71023, 50627, 'derived', "the display's base", role='object'),
     spawn('pt_display_beam', 'Pre-Tutorial - Activate Beam', 71131, 50627, 'derived', "the display's beam", role='object')]
    + ring('pt_ring', 'Pre-Tutorial - Objective Ring w/Beacon Sound', 72363, 50626, 6.0, 3, 'Objective 2 "walk through the rings" (WorldLocation2 50626 area)', role='object')
)

SPAWNS = (
    list(PROTOCOL_UNITS) +
    [spawn('noelia', 'Noelia', 47431, 50629, 'derived', 'Cryo Awakening Protocol 10108 receiver location', role='helper')]
    + ring('holobot_w', 'Holobot', 47436, 50633, 8.0, 5, 'Objective 19320 area 1 (radius 15)')
    + ring('holobot_e', 'Holobot', 47436, 50634, 8.0, 5, 'Objective 19320 area 2 (radius 15)')
    # Cryo-Recovery: Rise and Shine 6992
    + [spawn('pheydra_cryo', 'Axis Pheydra', 49941, 25751, 'guess', 'Rise and Shine giver, at the Cryo-Recovery link', role='helper'),
       spawn('scanner_console', 'Cerebral Scanner Console', 50312, 39821, 'derived', 'Objective 12875 marker', role='object'),
       spawn('suspicious_citizen', 'Particularly Suspicious Citizen', 54184, 42659, 'derived', 'Objective 19154 marker', role='object'),
       spawn('pheydra_tram', 'Axis Pheydra', 71210, 50529, 'derived', 'Objective 19190 marker "near the tram"', role='helper'),
       spawn('myrcalus_holo', 'Emperor Myrcalus', 52584, 42655, 'derived', 'Rise and Shine 6992 receiver location', role='helper')]
    + [spawn('citizen_%d' % i, 'Apprehensive Citizen', c, w, 'guess',
             'Objective 12875 target; the unreferenced floor anchors beside the scanner console')
       for i, (c, w) in enumerate(zip([52546, 52549, 52550, 52551, 52552], [39813, 39814, 39815, 39816, 39817]), 1)]
    + ring('phantom', "Jaillyn's Phantom", 71087, 50326, 15.0, 4, 'Objective 19156 area (radius 45), TargetGroup 14036')
    + ring('scared_guard', 'Scared Arkship Guard', 71115, 50326, 6.0, 3, 'Objective 19156: the guards the phantoms hold',
           role='flavour', start=0.5)
    # Mondo's Lab: Moving Targets 6994
    + [spawn('mondo', 'Mondo Zax', 54243, 25217, 'derived', 'Objective 16149 marker', role='helper'),
       spawn('rehabilitator', 'Cerebral Rehabilitator', 52246, 41283, 'derived', 'Objective 19183 marker', role='object')]
    + ring('citizen_a', 'Unfortunate Citizen', 52178, 25733, 8.0, 3, 'Objective 12873 area 1 (radius 29), TargetGroup 14041')
    + ring('citizen_b', 'Unfortunate Citizen', 52178, 41305, 8.0, 3, 'Objective 12873 area 2 (radius 37)', start=0.5)
    # Behavioral Research Facility: Misplaced Mordesh 7013, Burning Trees 7017, Seizing the Saboteur 7018
    + [spawn('kezrek', 'Kezrek Warbringer', 32864, 25529, 'derived', 'Moving Targets 6994 receiver location', role='helper'),
       spawn('orderly', 'Chief Orderly', 71165, 50360, 'derived', 'Objectives 16103/16104 marker', role='helper')]
    + ring('sapling', 'Sapling', 50883, 40514, 20.0, 6, 'Objective 16111 area (radius 93): incinerate 2', role='object')
    + [spawn('jaillyn', 'Psi-Armored Jaillyn Sweetspur', 71195, 40631, 'derived', 'Objective 12806 marker', role='boss'),
       spawn('pheydra_prisoner', 'Axis Pheydra', 71182, 50384, 'derived', 'Objective 19185 marker on the Main Bridge', role='helper'),
       spawn('pheydra_bridge', 'Axis Pheydra', 52557, 41413, 'derived', 'Seizing the Saboteur 7018 receiver location', role='helper')]
    # Departures: Ready for the Big Time 7057
    + [spawn('artemis', 'Artemis Zin', 51117, 40658, 'derived', 'Objective 16131 marker', role='helper'),
       spawn('juro', 'Chancellor Juro Takigurian', 62234, 46190, 'derived', 'Objective 19198 marker', role='helper'),
       spawn('terminal_lb', 'Departures Terminal: Levian Bay', 51014, 26122, 'derived', 'Objective 12936 marker', role='object'),
       spawn('terminal_ci', 'Departures Terminal: Crimson Isle', 33803, 26123, 'derived', 'Objective 17992 marker', role='object')]
)

TUTORIAL = {
    'variant': 'arkship',
    'faction': 'dominion',
    'label': 'guess',
    'basis': 'The 2015 Reloaded Destiny as the client\'s tables hold it (Quest2 zone 1678 tree: Cryo Awakening Protocol 10108, Rise '
             'and Shine, Moving Targets, Misplaced Mordesh, Burning Trees Busting Skulls, Seizing the Saboteur, Ready for the Big '
             'Time); the tram and the teleporters are server-side, as on the Exile arkship.',
    'first_quest_giver': 47431,
    'quest_teleports': [],
    'protocol': PROTOCOL,
    'objective_teleports': [
        {'objective': 16148, 'to': 'mondo_lab', 'basis': 'Moving Targets "Board the tram to the Garden of the Vigilant"'},
        {'objective': 16058, 'to': 'brf', 'basis': 'Moving Targets "Use the teleporter in Mondo\'s Lab"'},
        {'objective': 19186, 'to': 'main_bridge', 'basis': 'Seizing the Saboteur: the prisoner secured, the escort to the Main Bridge '
                                                           '(teleporter prop 54266 "BRF to Main Bridge")'},
        {'objective': 19189, 'to': 'departures', 'basis': 'Ready for the Big Time "Take the teleporter to Departures Terminal B"'},
    ],
    'escorts': [],
    # Misplaced Mordesh "Defend the Chief Orderly from test subjects": the server's waves (no PublicEvent of this map).
    'defenses': [{'after': 16103, 'objective': 16104, 'wl': 50360, 'radius': 12.0,
                  'waves': [[71168, 71169, 71168], [71169, 71168, 71169], [71206]],
                  'basis': 'Creature2 71168/71169 "Mordesh Test Subject - Attacker" and 71206 "Prisoner 112676, the Ringleader"; '
                           'three waves around the Chief Orderly (design)'}],
    # Seizing the Saboteur: the defeated saboteur to secure appears where the boss falls.
    'on_death': [{'creature_id': 71195, 'spawn': 71178, 'basis': 'Creature2 71178 "Jaillyn Sweetspur (DEFEATED, NEEDS SECURING)", '
                                                                   'objective 19186'}],
    'voyage': 7057,
    'departures': [
        {'creature_id': 51014, 'destination': 'levian_bay', 'objective_id': 12936, 'also': [19192]},
        {'creature_id': 33803, 'destination': 'crimson_isle', 'objective_id': 17992, 'also': [19192]},
    ],
    'locations': LOCATIONS,
    'destinations': {k: DESTINATIONS[k] for k in ('levian_bay', 'crimson_isle')},
    'prompts': [],
}

DOC = {
    'schema': 'bezgelor.instance.v2',
    'generated_by': 'tools/research/npe/gen_dominion_arkship.py (client tables via tools/research/q.py; no capture exists)',
    'slug': 'dominion-arkship',
    'name': 'The Destiny (Dominion arkship tutorial)',
    'kind': 'tutorial',
    'world_id': 1634,
    'world_asset': 'Map/DominionArkShipTutorial',
    'zone_ids': [1678, 1679, 1681, 1682, 1684, 1685, 1686, 1687, 2962, 2963, 2964, 2965, 2994, 2995, 2996, 2997, 3021, 3022, 4844],
    'public_event_ids': [],
    'level': {'min': 1, 'max': 3, 'source': 'derived', 'basis': 'Quest2 conLevel 1-3'},
    'group_size': {'max': 1, 'source': 'guess', 'basis': 'As the Exile arkship: the steps are scripted per player'},
    'lockout': {'period': 'none', 'source': 'guess', 'basis': 'A tutorial'},
    'coordinate_note': 'position = [x, y, z] with y up; yaw in degrees about +y',
    'labels': {'derived': 'client tables', 'reference': 'public record', 'guess': 'extrapolated; see basis'},
    'entrances': [dict(LOCATIONS['cap_start'], kind='start')],
    'spawns': SPAWNS,
    'encounters': [],
    'tutorial': TUTORIAL,
    'sources': ['https://wildstar.fandom.com/wiki/The_Destiny'],
}

if __name__ == '__main__':
    with open(OUT, 'w') as f:
        json.dump(canonicalise(DOC), f, indent=1)
        f.write('\n')
    print('wrote', OUT, len(SPAWNS), 'spawns')
