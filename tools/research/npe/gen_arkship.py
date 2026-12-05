"""Generate the Exile arkship tutorial (the Gambler's Ruin, world 1537) instance data
(bezgelor.instance.v2 plus a `tutorial` block, variant "arkship") from the client
tables. There is no spawn capture of this map anywhere: every spawn is placed on
the map's own WorldLocation2 anchors (quest givers and receivers on their quest's
receiver location, enemies inside their objective's area, objects on their
objective marker), labelled derived when the anchor names the creature's spot
and guess otherwise. docs/dungeons/exile-arkship.md explains the joins.

    RESEARCH_CACHE=<dir with tbl.pkl> python3 tools/research/npe/gen_arkship.py
"""
import json, math, os, sys
import os as _os
import sys as _sys
_sys.path.insert(0, _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), '../..', 'provenance'))
from canon import canonicalise  # noqa: E402  (provenance + basis, docs/design/provenance.md)

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from gen_npe import WL, yaw_deg, pos, loc, spawn, DESTINATIONS  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
OUT = os.path.join(ROOT, 'apps/bezgelor_data/priv/data/instances/exile-arkship.json')


def ring(sid, label, creature_id, wl_id, radius, n, basis, role='add', start=0.0, source='guess'):
    """`n` spawns on a circle of `radius` around WorldLocation2 `wl_id` (its height)."""
    w = WL[wl_id]
    out = []
    for i in range(n):
        a = start + 2 * math.pi * i / n
        p = [w['position0'] + radius * math.cos(a), w['position1'], w['position2'] + radius * math.sin(a)]
        out.append(spawn('%s_%d' % (sid, i + 1), label, creature_id, p, source,
                         '%s; on a %.0f-unit circle around WorldLocation2 %d' % (basis, radius, wl_id), role=role,
                         yaw=round(math.degrees(a + math.pi), 1)))
    return out


LOCATIONS = {
    'cap_start': loc(50230, 'Cryo Awakening Protocol start', 'guess',
                     'WorldLocation2 50230 (with 50580/50582 on the same spot) at the far end of zone 4813: the zone\'s anchors '
                     'line up from it to Noelia (50246) and the final platform (50570)'),
    'cryo_bay': loc(52949, 'Cryogenics Bay, the cryopods (awake)', 'guess',
                    'WorldLocation2 52949 among the cryopod anchors (50238, 41353/41354, 41548) beside the Cryo Controls '
                    '(Cryo Crisis objective 15736, WorldLocation2 37488)'),
    'medbay': loc(23805, 'Medbay, the tram stop', 'guess',
                  'WorldLocation2 23805 at the Medbay\'s east end, the end facing the Cryogenics Bay tram (objective 15728)'),
    'command_deck': loc(24608, 'Command Deck, the teleporter from the Medbay', 'guess',
                        'WorldLocation2 24608 (duplicated as 37313) on the deck\'s upper floor, 54 units from Commander Durek (23437)'),
    'greenhouse': loc(23506, 'Greenhouse, the teleporter from the Command Deck', 'guess',
                      'WorldLocation2 23506 at the Greenhouse entrance (an older version\'s objective 10489 marker), 42 units '
                      'from Queen Myala (23626)'),
    'docking': loc(23882, 'Docking Bay, the teleporter from the Greenhouse', 'guess',
                   'WorldLocation2 23882 (an older version\'s objective 10541/17999 marker) in Docking Bay zone 2991'),
}

# The Protocol's own units (Creature2 "Pre-Tutorial - ..."): the scanner on its step's anchor, the objective rings on
# the rings' anchor area (three, up the steps: places guessed), the display with its base and beam on its anchor, a
# hint arrow on each step (removed when the step is done). The Nexus hologram appears over the display once it is
# reached (the protocol's step `shows`).
PROTOCOL_UNITS = (
    [spawn('pt_scanner', 'Pre-Tutorial - Scanner', 71215, 50232, 'derived', 'Objective 1 "walk into the scanner" (WorldLocation2 50232)', role='object'),
     spawn('pt_display', 'Pre-Tutorial - Display', 70991, 50245, 'derived', 'Objective 3 "activate the display ahead" (WorldLocation2 50245)', role='object'),
     spawn('pt_display_base', 'Pre-Tutorial - Activate Object Base', 71023, 50245, 'derived', "the display's base", role='object'),
     spawn('pt_display_beam', 'Pre-Tutorial - Activate Beam', 71131, 50245, 'derived', "the display's beam", role='object')]
    + ring('pt_ring', 'Pre-Tutorial - Objective Ring w/Beacon Sound', 72363, 50244, 6.0, 3, 'Objective 2 "walk through the rings" (WorldLocation2 50244 area)', role='object')
)

SPAWNS = (
    list(PROTOCOL_UNITS) +
    # Cryo Awakening Protocol (zone 4813, the 2015 Reloaded pre-tutorial)
    [spawn('noelia', 'Noelia', 47431, 50246, 'derived', 'Cryo Awakening Protocol 10045 receiver location', role='helper')]
    + ring('holobot_w', 'Holobot', 47436, 50247, 8.0, 5, 'Objective 19141 area (radius 15) of TargetGroup 13001 "Pre-Tutorial - Combat Kill Targets"')
    + ring('holobot_e', 'Holobot', 47436, 50248, 8.0, 5, 'Objective 19141 area (radius 15)')
    # Cryogenics Bay: Cryo Crisis 6735
    + [spawn('deadeye', 'Deadeye Brightland', 30536, 41548, 'guess',
             'Cryo Crisis giver; the cryopod anchor nearest the Cryo Controls, facing them', role='helper'),
       spawn('sadie', 'Sadie Brightland', 30995, 38698, 'guess', 'freed from her pod by the Cryo Controls (objective 15736)', role='helper'),
       spawn('cryo_controls', 'Cryo Controls', 54818, 37488, 'derived', 'Objective 15736 marker', role='object')]
    + ring('sabotage_bot_a', 'Sabotage Bot', 70943, 50235, 14.0, 3, 'Objective 15739 area 1 (radius 47)')
    + ring('sabotage_bot_b', 'Sabotage Bot', 70943, 50236, 10.0, 3, 'Objective 15739 area 2 (radius 33)', start=0.5)
    # Medbay: Medbay Mayhem 6832
    + [spawn('victor', 'Victor Lazarin', 30537, 37456, 'derived', 'Cryo Crisis 6735 receiver location', role='helper')]
    + ring('saboteur', 'Dominion Saboteur', 70955, 23734, 18.0, 3, 'Objective 16086 area (radius 51), TargetGroup 14067')
    + ring('medbot', 'Malfunctioning Medbot', 30869, 23734, 10.0, 3, 'Objective 16086 area, TargetGroup 14067', start=1.0)
    # Command Deck: Deck Sweeper 6758
    + [spawn('durek', 'Commander Durek', 49424, 23437, 'derived', 'Medbay Mayhem 6832 receiver location', role='helper')]
    + [spawn('draken_%d' % i, 'Draken Agent', 45915, w, 'guess',
             'Unreferenced deck-floor anchor inside objective 15759\'s area (39156, radius 122); TargetGroup 6376')
       for i, w in enumerate([40767, 40768, 40769], 1)]
    + [spawn('mechari_%d' % i, 'Mechari Agent', 45929, w, 'guess', 'Unreferenced deck-floor anchor inside objective 15759\'s area')
       for i, w in enumerate([40770, 40771, 40772], 1)]
    # Greenhouse: Green Thumb 6742, Warbot Worries 8913
    + [spawn('myala_greenhouse', 'Queen Myala Everstar', 30539, 23626, 'derived', 'Deck Sweeper 6758 / Green Thumb 6742 receiver location',
             role='helper'),
       spawn('durek_greenhouse', 'Commander Durek', 34355, 23627, 'guess',
             'Warbot Worries giver in the Greenhouse; the Greenhouse receiver anchor of quest 8796 / objective 16035', role='helper')]
    + ring('taproot', 'Terrified Taproot', 49039, 39317, 6.0, 2, 'Objective 15784 area 1 (radius 28), TargetGroup 6912', role='object')
    + ring('celery', 'Seared Celery', 49051, 39318, 6.0, 2, 'Objective 15784 area 2 (radius 29), TargetGroup 6912', role='object')
    + ring('radish', 'Roasted Radish', 49052, 39317, 12.0, 2, 'Objective 15784 area 1, TargetGroup 6912', role='object', start=1.5)
    + ring('chua_inc', 'Chua Incinerator', 45913, 50267, 25.0, 2, 'Objective 19139 area 1 (radius 137), TargetGroup 12995')
    + ring('chua_sab', 'Chua Saboteur', 45914, 50268, 25.0, 2, 'Objective 19139 area 2 (radius 127), TargetGroup 12995')
    + ring('cassian_soldier', 'Cassian Soldier', 45931, 50267, 40.0, 2, 'Objective 19139 area 1', start=0.8)
    + ring('cassian_medic', 'Cassian Medic', 45932, 50268, 40.0, 2, 'Objective 19139 area 2', start=0.8)
    + [spawn('cassian_commander', 'Cassian Commander', 49582, 37799, 'guess', 'Centre of objective 15962\'s area (radius 96); TargetGroup 12995'),
       spawn('warbot', 'Eradicator Warbot', 45934, 37751, 'derived', 'Objective 16009 marker "Destroy the Eradicator Warbot"', role='boss')]
    # Docking Bay: Nexus, Ho! 6760
    + [spawn('myala_docking', 'Queen Myala Everstar', 47748, 38534, 'derived', 'Warbot Worries 8913 receiver location', role='helper'),
       spawn('rhoda', 'Professor Rhoda Wellspring', 62232, 50283, 'derived', 'Nexus, Ho! objective 15901 marker', role='helper'),
       spawn('terminal_nw', 'Departures Terminal: The Northern Wilds', 33710, 50686, 'derived',
             'Objective 19333 "via the Northern Wilds" marker', role='object'),
       spawn('terminal_eg', 'Departures Terminal: Everstar Grove', 33711, 50687, 'derived',
             'Objective 19334 "via Everstar Grove" marker', role='object'),
       spawn('avra', 'Avra Darkos', 46505, 25030, 'derived', 'Mysteries of the Eldan 9552/9555 receiver location', role='helper'),
       spawn('relic_room_door', 'Relic Room Door', 35672, 23503, 'guess',
             'Creature2 35672 at the Relic Room entrance anchors (23503/23504, zone 1078), kept closed: the Relic Room '
             'content (Mysteries of the Eldan) cannot start since Reloaded', role='object')]
)

PROMPTS = [
    {'on': 'arrival', 'tutorials': [122, 124], 'basis': 'Tutorial 122 Movement, 124 Camera: the Cryo Awakening Protocol teaches movement '
                                                       'and camera (Reloaded dev blog, 25 Aug 2015)'},
    {'on': 'accepted', 'quest': 10045, 'tutorials': [363, 128, 276, 277, 278, 279, 280, 281],
     'basis': 'Tutorial 363/128 Limited Action Set, 276-281 Class Resource: "destroy holobots" with the action bar'},
    {'on': 'accepted', 'quest': 6735, 'tutorials': [154, 360, 371], 'basis': 'Tutorial 154 Objective Directions, 360/371 quest icons'},
    {'on': 'objective', 'quest': 6735, 'index': 1, 'communicator': 4518,
     'basis': 'CommunicatorMessages 4518 (flag 1, Cryo Crisis): Deadeye thanks the player once Sadie is freed'},
    {'on': 'accepted', 'quest': 6832, 'tutorials': [73, 271], 'communicator': 4560,
     'basis': 'Tutorial 73 Telegraphs, 271 Dash (the first real fight); CommunicatorMessages 4560 (flag 1, Medbay Mayhem)'},
    {'on': 'accepted', 'quest': 8913, 'tutorials': [318], 'communicator': 7784,
     'basis': 'Tutorial 318 Interrupt Armor (the Eradicator Warbot); CommunicatorMessages 7784 (flag 3) Durek\'s reminder'},
    {'on': 'accepted', 'quest': 6760, 'tutorials': [157], 'basis': 'Tutorial 157 Map (the departure choice)'},
    {'on': 'objective', 'quest': 6735, 'index': 2, 'communicator': 7717,
     'basis': 'CommunicatorMessages 7717 (Deadeye): "Meet us at the tram" once the Sabotage Bots (15739) are down'},
    {'on': 'accepted', 'quest': 6742, 'communicator': 4605, 'basis': 'CommunicatorMessages 4605 (Myala): the planters (Green Thumb)'},
    {'on': 'objective', 'quest': 8913, 'index': 0, 'communicator': 7714,
     'basis': 'CommunicatorMessages 7714 (Durek): the warbot and its shield generators, after the Dominion troops (19139)'},
    {'on': 'objective', 'quest': 8913, 'index': 1, 'communicator': 7649,
     'basis': 'CommunicatorMessages 7649 (Myala): "Use the teleporter ... Docking Bay" once the Warbot (16009) is destroyed'},
]

def barrier_at(z):
    """A point of the protocol's corridor (x 4605.7) at `z`, its height interpolated between the anchors."""
    pts = sorted((WL[w]['position2'], WL[w]['position1']) for w in (50230, 50232, 50244, 50245, 50246, 50249))
    for (z0, y0), (z1, y1) in zip(pts, pts[1:]):
        if z0 <= z <= z1:
            return [4605.7, round(y0 + (y1 - y0) * (z - z0) / (z1 - z0), 2), z]
    return [4605.7, WL[50246]['position1'], z]


# The Cryo Awakening Protocol (zone 4813): Noelia's voiced lines (LocalizedText whose soundEventId is a
# Play_Arkship_Pre_Tutorial_Noelia_* SoundEvent) say each step; its only quest objective is the Holobots, the
# other steps are places on the corridor (the zone's anchors, in order). The Pre-Tutorial - Objective Barrier
# (Creature2 71080, a holo force field) holds each section until its step is done ([JT]: sections behind
# invisible walls); its places are guesses, halfway between the anchors.
PROTOCOL = {
    'quest': 10045,
    'guide': 47431,
    'barrier': 71080, 'hint': 71142,
    'voice_range': 200.0,
    'arrival': [[696988, 7800], [696989, 12000], [687312, 9000]],
    'steps': [
        {'wl': 50232, 'radius': 4.0, 'lines': [[687579, 5700], [687580, 7200]], 'opens': 0,
         'basis': 'Objective1/2: "walk into the scanner" (WorldLocation2 50232)'},
        {'wl': 50244, 'radius': 14.15, 'lines': [[687581, 4800], [687584, 9700]], 'opens': 1,
         'basis': 'Objective3: "walk through the rings" (50244, its radius)'},
        {'wl': 50245, 'radius': 4.0, 'lines': [[687585, 4600]], 'opens': 2, 'shows': [71227],
         'basis': 'Objective4: "activate the display ... speak with my avatar" (50245, before Noelia 50246)'},
    ],
    'quest_lines': {'accepted': [[686750, 4800], [686769, 9700]], 'achieved': [[687586, 4300]],
                    'completed': [[686770, 5200], [687587, 7400], [687588, 6800]]},
    'completed_opens': 3,
    'exit': {'wl': 50570, 'radius': 6.0, 'lines': [[700554, 5800], [700555, 9800]], 'to': 'cryo_bay',
             'basis': 'Outro: "proceed to the exit located at the top of these platforms" (50570, the tall final platform [JT])'},
    'barriers': [barrier_at(z) for z in (445.0, 398.0, 365.0, 335.0)],
    'line_basis': 'each line is [LocalizedText id, ms]: its text length at 70 ms a character, 3 s at least (design)',
    'label': 'guess',
}

TUTORIAL = {
    'variant': 'arkship',
    'faction': 'exile',
    'label': 'guess',
    'basis': 'The 2015 Reloaded Gambler\'s Ruin as the client\'s tables hold it (Quest2 zone 799 tree: Cryo Awakening Protocol, '
             'Cryo Crisis, Medbay Mayhem, Deck Sweeper, Green Thumb, Warbot Worries, Nexus, Ho!), its order from the quests\' '
             'prerequisites and the public record (wildstar.fandom.com The_Gambler\'s_Ruin). The tram and the teleporters are '
             'server-side: no Spell4 Teleport effect points into world 1537, so each "Ride the tram" / "Take the teleporter" '
             'step moves the player when its EnterArea objective completes.',
    'first_quest_giver': 47431,
    'quest_teleports': [],
    'protocol': PROTOCOL,
    'objective_teleports': [
        {'objective': 15728, 'to': 'medbay', 'basis': 'Cryo Crisis "Ride the tram to the Medbay" (EnterArea 5704)'},
        {'objective': 15743, 'to': 'command_deck', 'basis': 'Medbay Mayhem "Take the teleporter from the Medbay to the Command Deck"'},
        {'objective': 16216, 'to': 'greenhouse', 'basis': 'Deck Sweeper "Take the teleporter to the Greenhouse from the Command Deck"'},
        {'objective': 19140, 'to': 'docking', 'basis': 'Warbot Worries "Take the teleporter to the Docking Bay from the Greenhouse"'},
    ],
    'escorts': [{'quest': 6742, 'rescue': 15784, 'deliver': 15970,
                 'basis': 'Green Thumb: "Rescue Veggies" then "Lead the Veggies to a safe planter" (two planter markers, '
                          'WorldLocation2 39321/39322). Escorts are not built: reaching a planter delivers every veggie '
                          'rescued so far (design)'}],
    'voyage': 6760,
    'departures': [
        {'creature_id': 33710, 'destination': 'northern_wilds', 'objective_id': 19333},
        {'creature_id': 33711, 'destination': 'everstar_grove', 'objective_id': 19334},
    ],
    'locations': LOCATIONS,
    'destinations': {k: DESTINATIONS[k] for k in ('northern_wilds', 'everstar_grove')},
    'prompts': PROMPTS,
}

DOC = {
    'schema': 'bezgelor.instance.v2',
    'generated_by': 'tools/research/npe/gen_arkship.py (client tables via tools/research/q.py; no capture exists)',
    'slug': 'exile-arkship',
    'name': 'The Gambler\'s Ruin (Exile arkship tutorial)',
    'kind': 'tutorial',
    'world_id': 1537,
    'world_asset': 'Map/ExileArkShipTutorial',
    'zone_ids': [799, 843, 1069, 1070, 1071, 1072, 1073, 1074, 1075, 1076, 1077, 1078, 2268, 2987, 2988, 2989, 2990, 2991, 4813, 4947],
    'public_event_ids': [],
    'level': {'min': 1, 'max': 3, 'source': 'derived', 'basis': 'Quest2 conLevel 1-3; 327+328 xp reach level 2, +527+528 level 3 (XpPerLevel)'},
    'group_size': {'max': 1, 'source': 'guess', 'basis': 'World 1537 flags 0x5 (0x1 like the instanced shiphand maps); the steps are scripted per player'},
    'lockout': {'period': 'none', 'source': 'guess', 'basis': 'A tutorial'},
    'coordinate_note': 'position = [x, y, z] with y up; yaw in degrees about +y',
    'labels': {'derived': 'client tables', 'reference': 'public record', 'guess': 'extrapolated; see basis'},
    'entrances': [dict(LOCATIONS['cap_start'], kind='start')],
    'spawns': SPAWNS,
    'encounters': [],
    'tutorial': TUTORIAL,
    'sources': ['https://wildstar.fandom.com/wiki/The_Gambler%27s_Ruin',
                'https://web.archive.org/web/2015/https://www.wildstar-online.com/en/news/ (Reloaded dev blog, 25 Aug 2015)'],
}

if __name__ == '__main__':
    with open(OUT, 'w') as f:
        json.dump(canonicalise(DOC), f, indent=1)
        f.write('\n')
    print('wrote', OUT, len(SPAWNS), 'spawns')
