# Floating quest objects (2026-11-30)

Quest units the capture placed on something the world data lacks, most often the deck of a ship the
capture never saw. The Ship Controls of "Last Resistance" (quest 5594, bez-in1x) and of Camp Icefury
(quest 3963, bez-ujtb) stood 6 m above the ground, and the client offers a click only within 5 m.

## Method

Every captured simple object (entity types 10 and 32) that a quest uses (a non-kill objective's
reward-pane target group, a type 12 objective's unit, a quest giver or receiver), with its height
above the client terrain (`BezgelorData.Terrain`, Western, Eastern, NewCentral and
NewPlayerExperience maps; the arkship tutorials have no terrain file). The terrain is only the
ground: buildings, docks, Thayd and water are not in it, so a unit high above it usually stands on
something real.

A unit is moved only when the terrain and an independent source agree within 1.5 m on where the
ground is: where a reporting player stood, a captured unit standing beside it, or an objective
marker that is not the unit's own position (markers are usually placed at the unit itself, so they
repeat the capture's height). A unit at most 4.5 m above the ground stays: the 5 m reach gets to it.

## Levels 1 to 15

1,039 quest objects checked, 2 without terrain under them (world 3460). 311 spawns of 70 creatures
stand more than 2 m above the terrain; 36 creatures more than 4.5 m.

- Moved: Camp Icefury ship controls 27196 at (4530.8, -694.3, -5196.1) to y -700.2 (report 22's
  player stood 1.6 m away at -700.2; terrain -700.25). Last Resistance's 39962 was already moved
  (ef2ad3449).
- Documented with a reason in `apps/bezgelor_world/test/bezgelor_world/floating_quest_interactables_test.exs`:
  by design (flying Whimfibers, Bingberries in trees, the Thayd relic displays), proven reachable
  (quest 5868's Eldan Terminal, completed by players in production; a relay with a unit standing
  beside it), unverified (no evidence either way), and needs evidence:
  - the Q4525 reactor core and coolant vents (16637, 16737, 16762), 21 to 41 m up, on the Protostar
    transport ship (16635, 16765, 16766) that the capture never saw;
  - the Protostar Crash Victim quest giver (50747), Tremor Ridge, perhaps on the same ship;
  - Levian Bay's Shuttle Navigation zone exit console (46980, quest 5866), perhaps on a shuttle;
  - Camp Icefury's second ship controls (27196 at 4518.0, -694.9, -5164.1): moved to the terrain
    (y -701.125) on 2026-11-30 after the owner met a floating, unclickable panel on vm1 (retest 5d).

## The client's own map props near both places

The area files' PROp records (`tools/research/npe/prop_bindings.py` `read_area_props/3`):

- Neither Camp Icefury nor the Megatech Station dock has a ship prop: the Icestalker Cruisers
  (20990, 20991, Imperium transport models) and the Last Resistance transport were server units.
- Camp Icefury's west perimeter is drawn with PRP_Fence_ImperiumMilitary_000 props (x about 4488
  to 4500, z -5132 to -5203). The Barrier Control Panel is both a map prop (866696 and 1121016) and
  the captured unit 12653 ("Barrier Control Panel - Objective - Q3487"), at (4488.8, -701.0,
  -5182.2). No laser-barrier prop is within 70 m. The fence door, 16799 "Icefury Fence Door - Door
  - W917", is a door unit (creation type 4) with an invisible model that the capture never saw.
- Nothing within 70 m of the Megatech dock stands at the height the reporting players stood
  (-926.6, terrain -940.9); what they stood on is not in the area props read here.

## Levels 16 and up (not changed; listed for later)

354 spawns of 94 creatures more than 2 m above the terrain; 64 creatures more than 4.5 m. "move-evidence"
means the terrain and an independent source agree, which is not yet a reason to move it.

| World | Creature | Spawns | Highest (m) | Level | Evidence | Description |
|---|---|---|---|---|---|---|
| 22 | 38434 | 48 | 147.0 | 38 | move-evidence | Wilderrun - 2 - Q7907 - Soulrot Survivor - Soulrot Canister- |
| 22 | 32201 | 1 | 112.6 | 21 | needs-evidence | Voreth Chain Southeast Visible - Auroria T4E2 - HCon |
| 22 | 31272 | 1 | 106.9 | 21 | needs-evidence | Voreth Chain Northwest Visible - Auroria T4E2 - HCon |
| 22 | 32202 | 1 | 106.6 | 21 | needs-evidence | Voreth Chain Southwest Visible - Auroria T4E2 - HCon |
| 22 | 30990 | 1 | 103.5 | 21 | needs-evidence | Voreth Chain Northeast Visible - Auroria T4E2 - HCon |
| 22 | 28522 | 1 | 101.6 | 37 | needs-evidence | Surveillance Terminal 2 - Q6407/6408 Quest Object - RR |
| 22 | 53855 | 1 | 96.7 | 34 | needs-evidence | Wilderrun DOM - Darkwitch Totem - Relic Quest Giver Q9146 -  |
| 22 | 38190 | 8 | 95.5 | 38 | needs-evidence | Wilderrun - 2 - Q7905 - Unchained - Kel Ulgar Captive Cage - |
| 22 | 27996 | 1 | 24.5 | 35 | needs-evidence | Communications Relay - Wilderrun - Tract 1 - Q6268 |
| 22 | 28159 | 1 | 24.2 | 18 | needs-evidence | Q6324 - Dominion Cannon - Obj 2 |
| 22 | 27994 | 1 | 22.8 | 35 | needs-evidence | Communications Relay Wisdom - Wilderrun - Tract 1 - Q6268 |
| 22 | 28081 | 1 | 21.3 | 18 | needs-evidence | Q6324 - Dominion Cannon - Obj 1  |
| 22 | 28074 | 1 | 21.2 | 18 | needs-evidence | Q6324 - Dominion Cannon |
| 22 | 26797 | 1 | 17.4 | 17 | needs-evidence | Orbital Targeting Computer - Auroria - Tract 2 - JGP |
| 22 | 28815 | 1 | 11.9 | 19 | needs-evidence | Q6427 - Sealed Eldan Artifact |
| 22 | 48654 | 1 | 6.1 | 35 | needs-evidence | Judgment Panel 2 - Q6343 Obj 1 - Wilderrun - 1 - RR |
| 22 | 48655 | 1 | 6.0 | 35 | needs-evidence | Judgment Panel 3 - Q6343 Obj 1 - Wilderrun - 1 - RR |
| 22 | 48653 | 1 | 5.8 | 35 | needs-evidence | Judgment Panel 1 - Q6343 Obj 0 - Wilderrun - 1 - RR |
| 22 | 31082 | 2 | 5.7 | 20 | move-evidence | ore sample - q6733 - twh |
| 51 | 21918 | 1 | 252.0 | 23 | needs-evidence | Whitevale - 1 - Q5134 - Quest Object - Smuggler's Strongbox |
| 51 | 24943 | 2 | 116.4 | 25 | needs-evidence | Terraformer Console - Whitevale Tract 3.2 - BB2 |
| 51 | 22362 | 3 | 66.6 | 21 | move-evidence | Soulrot Elixir - Q5326 - Galeras Tract 4 Ep 6 - KLW |
| 51 | 53816 | 1 | 49.4 | 22 | needs-evidence | Thayd EXILE - The Eye of Hydris Display - Relic Quest Obj Q9 |
| 51 | 53838 | 1 | 49.4 | 41 | needs-evidence | Thayd EXILE - Cracked Dreg Skull Display - Relic Quest Obj Q |
| 51 | 53859 | 1 | 49.4 | 34 | needs-evidence | Thayd EXILE - Tresayne's Swordmaiden Helm Display - Relic Qu |
| 51 | 21825 | 2 | 48.6 | 17 | needs-evidence | Q4805 - Crimson Battle Standard - Banner D |
| 51 | 26268 | 1 | 35.0 | 28 | needs-evidence | Augmentation Core Terminal - Holdout Starter Q5826 - Whiteva |
| 51 | 26242 | 33 | 33.1 | 28 | needs-evidence | Electro Chains - Q5824 - Whitevale Tract 4 Ep 4 - KLW |
| 51 | 26048 | 1 | 29.0 | 28 | needs-evidence | Caretaker's Panel Gamma - Q5823 - Whitevale Tract 4 Ep 4 - K |
| 51 | 26050 | 1 | 28.9 | 28 | needs-evidence | Caretaker's Panel Alpha - Q5824 - Whitevale Tract 4 Ep 4 - K |
| 51 | 21360 | 1 | 25.5 | 18 | needs-evidence | Q4909 - Holdout Circle - Control Panel - Galeras - T3 |
| 51 | 26051 | 1 | 21.2 | 28 | needs-evidence | Caretaker's Panel Rho - Q5825 - Whitevale Tract 4 Ep 4 - KLW |
| 51 | 26372 | 1 | 20.2 | 28 | needs-evidence | Beckoning Hand - Q5934 Quest Giver Receiver- Whitevale Tract |
| 51 | 27361 | 1 | 19.8 | 28 | needs-evidence | Prison Force Field Controls - Q5932 Cell Release - Whitevale |
| 51 | 20282 | 1 | 19.2 | 23 | needs-evidence | Whitevale - 1 - Q5134 - Quest Object - Grismaran Fine Rum -  |
| 51 | 16670 | 1 | 17.5 | 18 | needs-evidence | Q4516 - Bandit Ship - The Dust Stalker's Access Panel |
| 51 | 26052 | 1 | 14.9 | 28 | needs-evidence | Caretaker's Panel Upsilon - Q5826 - Whitevale Tract 4 Ep 4 - |
| 51 | 26054 | 1 | 12.8 | 28 | needs-evidence | The Caretaker 0 -  Q5823 Quest Giver - Whitevale Tract 4 Ep  |
| 51 | 26168 | 1 | 9.6 | 28 | needs-evidence | Soulcore Propaganda Machine - Whitevale T4 - Q5850 - JBN |
| 51 | 27026 | 5 | 8.6 | 26 | needs-evidence | Protostar Fish Collector - Q5834 - Whitevale Tract 4.1 - BB3 |
| 51 | 24186 | 2 | 6.3 | 25 | move-evidence | Q5572 - Redmoon Chest - Whitevale - Tract 3 - Ep 3 - KMS |
| 51 | 21760 | 2 | 6.0 | 17 | needs-evidence | Q4805 - Crimson Battle Standard - Banner C |
| 51 | 26899 | 1 | 4.7 | 28 | needs-evidence | Control Panel - Whitevale T4 - Ep3 - Q5851 obj - JBN |
| 1061 | 38603 | 2 | 239.7 | 47 | needs-evidence | CONTROL PANEL #1 - Q7710/Q8036 Objective 0 - Grimvault Tract |
| 1061 | 38610 | 2 | 239.7 | 47 | needs-evidence | CONTROL PANEL #2 - Q7710/Q8036 Objective 0 - Grimvault Tract |
| 1061 | 38611 | 2 | 239.7 | 47 | needs-evidence | CONTROL PANEL #3 - Q7710/Q8036 Objective 0 - Grimvault Tract |
| 1061 | 38612 | 2 | 239.7 | 47 | needs-evidence | CONTROL PANEL #4 - Q7710/Q8036 Objective 0 - Grimvault Tract |
| 1061 | 36545 | 84 | 167.6 | 45 | needs-evidence | Falkrin Egg - Q7405 Malgrave T2 |
| 1061 | 42937 | 1 | 105.1 | 48 | needs-evidence | Q8574 - Turret Repair Point B - Grimvault T2E1 - MLB2 |
| 1061 | 42938 | 1 | 105.1 | 48 | needs-evidence | Q8574 - Turret Repair Point C - Grimvault T2E1 - MLB2 |
| 1061 | 42933 | 1 | 105.0 | 48 | needs-evidence | Q8574 - Turret Repair Point A - Grimvault T2E1 - MLB2 |
| 1061 | 42939 | 1 | 105.0 | 48 | needs-evidence | Q8574 - Turret Repair Point D - Grimvault T2E1 - MLB2 |
| 1061 | 42813 | 24 | 104.7 | 48 | needs-evidence | Q8573 Q8983 - Debris Pile - Grimvault T2E1 - MLB2 |
| 1061 | 35938 | 3 | 50.2 | 44 | needs-evidence | Q7423 - Protostar Miningbot - Jackhammers Blue - Malgrave Ta |
| 1061 | 35910 | 5 | 39.2 | 44 | move-evidence | Q7425 Highbed Samples - Highbed Mineral Sample - Malgrave Tr |
| 1061 | 52595 | 2 | 37.6 | 50 | needs-evidence | Q9055 - Swooned Scientist - Pink Chua - DOM - Grimvault T3E2 |
| 1061 | 58751 | 1 | 33.1 | 49 | needs-evidence | Hazardous Jobs Terminal - Grimvault T2 - Questgiver - CSC |
| 1061 | 52596 | 2 | 32.3 | 50 | needs-evidence | Q9055 - Swooned Scientist - Human M - DOM - Grimvault T3E2 - |
| 1061 | 52594 | 2 | 31.6 | 50 | needs-evidence | Q9055 - Swooned Scientist - Human F - DOM - Grimvault T3E2 - |
| 1061 | 38466 | 1 | 29.2 | 48 | needs-evidence | Fist of Azrion Entry - DOM - Grimvault T1E3 - MLB1 |
| 1061 | 35937 | 2 | 18.9 | 44 | needs-evidence | Q7423 - Protostar Miningbot - Drill Blue - Malgrave Tarct 2  |
| 1061 | 35881 | 5 | 17.4 | 44 | move-evidence | Q7427 - Timed Explosive - Collectable - Malgrave Tract 1 - D |
| 1061 | 52250 | 1 | 5.9 | 49 | needs-evidence | Hazadous Jobs Terminal - Grimvault - T2E1 - MLB2 |
| 1061 | 43095 | 1 | 5.2 | 49 | move-evidence | Hazardous Jobs Terminal - Grimvault - T2E1 - MLB2 |
