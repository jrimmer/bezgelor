# Quest steps that depend on server pieces we may not provide (2026-11-30)

Read-only audit for bead 'Audit: level 1-15 quest steps that depend on missing server pieces'. Why: the levelling bots send activations straight to the server, so they cannot see what a real player hits (a unit that was never spawned, a step with no place to go, a click the client never offers). The Celestion portal (quest 6844) was one such miss, found by players. Method and limits are at the end; every number below was computed from the data in this tree on origin/main `4d0ea9bd3`, and guesses are labelled.

## Scope

- Quests with `conLevel` <= 15: 2,300 rows (same cut as `tools/objective_teleports`), 2,287 with a real title (titles starting `[` are test or deleted rows and are dropped).
- **Available** = a creature that gives the quest has a spawn (captured, designed, instance or public-event data), or the quest is started by a communicator call, a starter-item drop or a `preq_item`: **1139** quests.
- **Launch zones** = the nine starter zones of the two sides (Exile: Northern Wilds 35, Everstar Grove 1414, Algoroc 13, Celestion 248; Dominion: Deradune 483, Levian Bay 1304, Crimson Isle 622, Ellevar 37, Auroria 75; the zone-to-side mapping is inferred from the zone's quest faction counts and from the reports, a guess). **327** available quests: Exile 144, Dominion 183.

## Findings, ranked

| # | What is missing | Objectives / quests (all available) | In the launch zones | Exile starter path |
|---|---|---|---|---|
| 1 | Work Order quests: every objective is type 31 ("Unknown31"), which the server does not drive | 144 quests | 48 | 24 |
| 2 | Quest collectables and objects never captured or designed: the objective's target units have no spawn anywhere | 104 objectives in 70 quests (type 32: 34) | 9 in 8 quests | 2: Scattered Supplies 3741, By the Throat 7539 |
| 3 | A quest-giver creature that exists but was never spawned, so the quest is never offered | 150 quests | 8 | 0 |
| 4 | A place-based step (EnterArea or data-less activation) with no marker, designed area or direction | 48 objectives in 44 quests | 18 quests | 8 |
| 5 | Quests with no giver creature and no other start (communicator, starter item, preq item) | 414 quests | 52 | 25 |
| 6 | Activation-only objectives whose spawned units have no activate spell, prompt or datacube | 16 objectives in 12 quests | 1 quests | 0 |
| 7 | Quests whose receiver (turn-in) creature was never spawned | 36 quests | 0 | 0 |

Not counted above and already covered elsewhere: steps that must move the player (`tools/objective_teleports`, coverage test, vm1 network drill: 28 of 30 pass), units floating out of reach (`docs/research/2026-11-30-floating-quest-interactables.md`), the Exile arkship tutorial (not offered to new characters).

## Launch-zone detail

### 2. Objects never captured (launch zones)

- q3741 (L4, Exile, zone 35) Scattered Supplies: objective 4813 type 32, target creature(s) [12919] of 1
- q5597 (L4, Dominion, zone 622) Dregs and Thieves: objective 8256 type 32, target creature(s) [24286] of 1
- q5856 (L3, Dominion, zone 1304) Find Artemis Zin: objective 15835 type 32, target creature(s) [46803] of 1
- q5856 (L3, Dominion, zone 1304) Find Artemis Zin: objective 15856 type 32, target creature(s) [47148] of 1
- q5858 (L3, Dominion, zone 1304) Eldan Excavation: objective 8836 type 32, target creature(s) [26257] of 1
- q6879 (L11, Dominion, zone 75) Blackout: objective 12627 type 32, target creature(s) [32796] of 1
- q6891 (L9, Dominion, zone 75) Bug Zapper: objective 12822 type 12, target creature(s) [33451] of 1
- q6913 (L10, Dominion, zone 75) Seeing is Believing: objective 12692 type 32, target creature(s) [32935] of 1
- q7539 (L5, Exile, zone 1414) By the Throat: objective 13651 type 32, target creature(s) [36246] of 1

All are collectable or quest objects (VirtualCollect or activation targets). No spawn in captured, designed or instance data, and no server code that spawns them (the references found are doc comments or unrelated numbers; I did not read each). A real player has nothing to click.

### 4. Place-based steps with no place (launch zones; needs review: another server rule or a script may place them)

- q3673 (L4, Exile, zone 35) Contact with Thayd: objective 13391 type 5
- q5573 (L3, Dominion, zone 622) Powering Down: objective 12870 type 5
- q5575 (L3, Dominion, zone 622) Seizing Power: objective 12871 type 5
- q5604 (L4, Dominion, zone 622) Tactical Demolitions : objective 15918 type 5
- q5868 (L3, Dominion, zone 1304) Enter the Station: objective 19084 type 5
- q6296 (L3, Exile, zone 1414) Nature's Uprising: objective 16132 type 5
- q6302 (L3, Exile, zone 1414) Waking Elderoot: objective 15731 type 5
- q7031 (L11, Dominion, zone 75) Augmentations for Analysis: objective 12904 type 5
- q9030 (L10, Exile, zone 248) Survivalist Expedition: objective 16240 type 5
- q9031 (L10, Exile, zone 248) Celestion Mining Expedition: objective 16239 type 5
- q9037 (L10, Exile, zone 248) Hunting for Eldan Relics: objective 16248 type 5
- q9059 (L10, Dominion, zone 483) Deradune Mining Expedition: objective 16314 type 5
- q9060 (L10, Dominion, zone 37) Mining Expedition: objective 16317 type 5
- q9065 (L10, Exile, zone 13) Algoroc Survivalist Expedition: objective 16331 type 5
- q9066 (L10, Dominion, zone 483) Deradune Survivalist Expedition: objective 16334 type 5
- q9076 (L10, Exile, zone 13) Hunting for Eldan Relics: objective 16376 type 5
- q9078 (L10, Dominion, zone 37) Hunting for Eldan Relics: objective 16382 type 5
- q9079 (L10, Dominion, zone 37) Survivalist Expedition: objective 16385 type 5

### 3. Givers never spawned (launch zones)

- q8117 (L3, Dominion, zone 622) Supply Drop
- q9130 (L3, Dominion, zone 1304) Welcome to Levian Bay
- q9131 (L3, Dominion, zone 622) Welcome to Crimson Isle
- q9132 (L3, Dominion, zone 622) Welcome to Crimson Isle
- q9133 (L3, Dominion, zone 1304) Welcome to Levian Bay
- q9134 (L3, Dominion, zone 622) Welcome to Crimson Isle
- q9135 (L3, Dominion, zone 1304) Welcome to Levian Bay
- q9427 (L10, Dominion, zone 75) The Hottest Fashions

Outside the launch zones the largest groups are zone 12 (32 quests), zone 2191 (22), zone 122 (12) and zone 936 (12): content the starter path does not reach.

### 6. Activation-only objectives with nothing activatable (guess: some are trails or kills the rules handle)

- q4743 (L11, other, zone 455) Fiery Vengeance: objective 6553 type 14, units [17397, 17398, 17399]
- q4743 (L11, other, zone 455) Fiery Vengeance: objective 7616 type 12, units [17397]
- q4743 (L11, other, zone 455) Fiery Vengeance: objective 7617 type 12, units [17398]
- q4743 (L11, other, zone 455) Fiery Vengeance: objective 7618 type 12, units [17399]
- q4767 (L14, other, zone 993) Pack Your Bags: objective 6972 type 12, units [20169]
- q4944 (L14, other, zone 993) Unlikely Heroes: objective 7038 type 10, units [19197, 19199, 19201]
- q6584 (L8, other, zone 78) Tracking Mistclaw: objective 14166 type 12, units [32369]
- q6672 (L6, other, zone 1557) Greenbough Guardian: objective 10392 type 10, units [30840]
- q6673 (L6, other, zone 1557) Firefighting: objective 11527 type 14, units [31645]
- q6878 (L11, Dominion, zone 75) Deciphering the Unknown: objective 12698 type 14, units [32742]
- q6972 (L10, other, zone 1580) Caretaker Showdown: objective 12919 type 10, units [33721]
- q8785 (L14, other, zone 79) Undermining Operation: objective 15894 type 14, units [45720]
- q8785 (L14, other, zone 79) Undermining Operation: objective 15895 type 14, units [52383]
- q9073 (L12, other, zone 1675) Protective Weaves: objective 16365 type 14, units [52989]
- q10520 (L2, other, zone 4961) Deconstruct the Construct: objective 21294 type 14, units [73500]
- q10523 (L2, other, zone 4961) Deconstruct the Construct: objective 21307 type 14, units [73500]

### 1. Work Orders: examples

- q10158 (L10, Exile, zone 13) Work Order: Novice Training Armor
- q10159 (L10, Exile, zone 248) Work Order: Novice Training Armor
- q10160 (L10, Dominion, zone 483) Work Order: Novice Training Armor
- q10161 (L10, Dominion, zone 37) Work Order: Novice Training Armor
- q10170 (L10, Exile, zone 13) Work Order: Novice Prototype Armor
- q10171 (L10, Exile, zone 248) Work Order: Novice Prototype Armor
- q10180 (L10, Dominion, zone 483) Work Order: Novice Prototype Armor
- q10181 (L10, Dominion, zone 37) Work Order: Novice Prototype Armor
- q10190 (L10, Exile, zone 13) Work Order: Novice Capstone Armor
- q10191 (L10, Exile, zone 248) Work Order: Novice Capstone Armor

`tradeskills/quest_hooks.ex` says it plainly: objective type 31 "is not understood and is not driven: those quests cannot progress here". 144 available quests have a type 31 objective as their only objective (flags 0, so none is optional); 48 of them are in launch zones, named Work Order, e.g. Novice Capstone Armor, Tailor Training.

## How each objective type is credited (levels 1-15, launch zones: objectives, quests)

From `quest/objective_rules.ex`, `zone/player_quests.ex` and `tradeskills/quest_hooks.ex` on this commit. 'Real client can' says whether an unmodified client sends what the server waits for.

| Type | Name | Objectives | Quests | Credited by | Real client can |
|---|---|---|---|---|---|
| 5 | ActivateEntity | 65 | 55 | activation, kill or interaction of a unit of the data/TargetGroup; a place marker when data-less | yes if the unit exists and is in reach |
| 31 | Unknown31 | 48 | 48 | not driven (Work Orders) | no |
| 12 | SucceedCSI | 48 | 30 | activation of the creature | yes if the unit exists, is in reach and has an activate spell or prompt |
| 32 | VirtualCollect | 28 | 26 | activation or kill of a unit of the TargetGroup | yes if the unit exists |
| 33 | CraftSchematic | 24 | 24 | each craft of the schematic | yes |
| 38 | ObtainSchematic | 24 | 24 | schematic output item in the bags | yes |
| 14 | ActivateTargetGroupChecklist | 23 | 22 | activation of each unit | yes if the units exist |
| 17 | EnterZone | 21 | 21 | ClientZoneChange, or the next move of a player already in the zone | yes |
| 22 | EnterArea | 20 | 15 | being inside the objective's marker (position) | yes if a marker or designed area exists |
| 4 | CollectItem | 20 | 16 | bag count; creature drops by design | yes if the item has a source |
| 8 | KillTargetGroups | 19 | 18 | kills | yes |
| 3 | TalkTo | 17 | 17 | interaction | yes |
| 2 | KillCreature | 13 | 13 | kills | yes |
| 11 | SpellSuccess | 4 | 2 | ClientCastObjectiveAbility / cast execution | yes |
| 37 | LearnTradeskill | 4 | 4 | tradeskill hook | yes |
| 10 | Unknown10 | 2 | 2 | activation (kill if data 0) | yes if the unit exists |
| 25 | CompleteEvent | 2 | 2 | public event result, or the marker as a designed stand-in | yes, by design |
| 24 | CompleteQuest | 2 | 1 | the other quest's completion | yes |
| 23 | ActivateTargetGroup | 1 | 1 | activation | yes if the units exist |
| 16 | KillTargetGroup | 1 | 1 | kills | yes |
| 18 | TalkToTargetGroup | 1 | 1 | interaction | yes |

## What I could not determine

- Whether the quest-starting 'nogiver' quests (414, 52 in launch zones) are started by an in-world trigger, an auto-accept chain or something the data does not show; they are not necessarily broken.
- Whether the place-based steps of finding 4 are placed by a script or the tutorial rather than by the data I checked (`Tutorial`, map scripts, `designed_calls`); I did not read every script.
- Spawns made at runtime by scripts or public events beyond the three public-event files I read (49 ids); an objective I list as unspawned could be spawned by a script. The nine launch-zone cases have no code reference that spawns them.
- Phase/visibility: a captured spawn can be limited to a quest state (`quest_checklist_idx`) or phase; I did not check whether the unit is visible to a player at the objective's step.
- Which of the 144 Work Orders matter for the first release (they are tradeskill content).
- Nothing here was tried in a client.

## Method

Python over `apps/bezgelor_data/priv/data` (quests, quest_objectives, TargetGroup, creature_spawns, designed_spawns, instances/*, public_event_*.json, world_locations, designed_quest_areas, quest_starter_drops) plus the raw Creature2 and CommunicatorMessages tables extracted with `tools/tbl_extractor` (giver and receiver links, activate spells). TargetGroups expanded as `Quest.Relations` does (types 1 and 9 creature lists, 10 and 11 groups of groups; type 3 faction groups skipped). Targets by objective type as in `ObjectiveRules`. Script: kept out of the tree; rerunnable by reading this section.

