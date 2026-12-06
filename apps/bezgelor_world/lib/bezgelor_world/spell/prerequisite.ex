defmodule BezgelorWorld.Spell.Prerequisite do
  @moduledoc """
  Prerequisite.tbl evaluation for the spell pipeline, ported from NexusForever
  `PrerequisiteManager.Meets`: each entry has up to three conditions (type,
  comparison, objectId, value), combined with AND (flags 0) or OR (flags 1).
  Conditions of type 0 are skipped; unhandled types and comparisons fail, as in
  NexusForever.

  Conditions are checked against a `BezgelorWorld.Spell.Unit` map. Handled types:

    * 4 Faction, for the harvesting factions only (the Faction2 children of 841 "Harvesting
      Nodes": 876 mining, 994 farming, 995 tree and 996 relic node): the unit's faction compared
      with `value`. Each gathering tool's damage rows name their node this way (29471-29474), so
      one row lands on a node, not both. The type's other rows (player and creature factions)
      stay unhandled.

    * 1 Level, 2 Race, 3 Class, 11 OtherPrerequisite, 6 QuestState
      (NexusForever's checks; race, class and the quest log (`:quests`) are on
      the units quest checks build).

    * 214 SpellBaseId - the unit knows the Spell4Base `objectId` (`:abilities`).
    * 221 - the Spell4Base `objectId` is on the unit's Limited Action Set
      (`:action_set`). NexusForever doesn't handle it ("Spell221 ... could be
      SpellBase"). The LAS reading comes from the Warrior auto-attack (Spell4 55543):
      its proxies cast Relentless Strikes if 221 holds for it, else Menacing Strike,
      else a plain strike. Every Warrior knows Relentless Strikes from level 1, so
      a "known" check (that's type 214) would make the other two unreachable.
    * 73 Vital - the unit's Vital `objectId` compared with `value` (Rampage:
      Kinetic Energy > 250). NexusForever has the check but disabled until it
      has vitals; this enables it (`BezgelorWorld.Spell.Vital`).
    * 15 UnderSpell - the unit is under (has an active) Spell4 `value`.
      NexusForever doesn't handle it. Units have no auras yet, so it's never
      Equal and always NotEqual: Relentless Strikes' Kinetic Energy grant is
      gated on "not under 42908".
    * 44 InTargetGroup - the unit is (Equal) or is not (NotEqual) in TargetGroup `value`: a
      creature whose Creature2 the group lists (TargetGroup types 1, and 10 and 11 through the
      groups they list; `BezgelorData.Paths.target_group_creatures/1`). The client's check
      (0x14049ee40) looks the group up by `value` and tests the unit with 0x3b4a20; Equal is the
      unit matching. A type 3 group lists factions (the gathering tools' cast targets, 1879
      "mining node or plant"): the unit's own faction is looked up. Tether Mine's trap (SummonTrap `dataBits05` 29445) is set off by no unit of
      the class pets' groups (9019-9024, 10493, 8414). Groups of other types (races, ...) hold
      no unit here.
    * 129 SpellObj - the unit has an active spell (aura) of Spell4Group
      `objectId` (Equal) or none (NotEqual), as the client's check walks the
      unit's spells. NexusForever names the type but has no check. Sprint's
      speed modifiers depend on it (group 539, the Sprinter item special).
    * 130 (NexusForever "Spell130") - the unit has an active spell of Spell4Group `objectId`
      cast by the other unit of the check (Equal) or none (NotEqual). The client (case 130 of
      the switch, 0x1404a2bd8) passes the other unit's id to 0x140469a70, which walks the unit's
      spells (+0x15c8) for one whose caster (+0x154) is that id and that the spell table (vtable
      +0x38) puts in the group; with no other unit, Equal fails and NotEqual holds; `value`
      isn't read. The area spells' preferred targets are the use: Mending Probes 41333's 43686
      is NotEqual group 743, the group of its own HoT 41334 (list 839), so the probes go first to
      allies without this Medic's probes (`Spell.AoeTargets`). The other unit is passed to
      `met?/3`; the unit's spells and their casters are `:aura_casters` (`{spell4_id,
      caster_guid}`).
    * 28 InCombat - the unit is in combat (Equal) or not (NotEqual), from its
      `:in_combat?` (the zone sets it for players: on a creature's threat
      list). NexusForever has the type but no handler. It gates resource
      builders: Flak Cannon's and Pulse Blast's Volatility (903), Mind Over
      Body's Psi Point (5060), so they build only in combat as in WildStar.
    * 227 EldanAugmentation227 ("Eldan augmentation requirement not met") - the AMP
      (EldanAugmentation id) `objectId` is among the unit's active AMPs (Equal) or is not
      (NotEqual); any other comparison is false. The client's function (case 0xe3 of
      FUN_1404a2100, vtable slot 0x198 -> 0x14049d760) takes the comparison and `objectId`
      (`value` is not read), requires the unit to be the local player and calls
      FUN_1403cdf50(player, objectId, active spec, 0), which scans the active action set's
      list of 16-bit AMP ids for it (and, while an unsaved edit is open, the edit's list):
      found is 1, not found 0; the comparison 1 returns that, 2 its negation, else 0. The
      unit's `:amp_ids` are the active set's committed AMP ids (`Spell.Unit`). The 18 uses
      gate the class abilities of level 16 (SpellLevel prerequisiteId). NexusForever names
      the type and has no check.
    * 59 SpellStack - the unit's stack count of the aura Spell4 `objectId`,
      compared with `value`. NexusForever names it Spell59 ("Spell
      requirements not met") with no check. The Medic's Power Charge is the
      evidence chain: Discharge's proxy spell 80382 casts "Power Charge"
      42569 while its stacks are under 2 (prerequisite 33154: 42569, <, 2)
      and casts 80383 - whose VitalModifier grants the Actuator and whose
      SpellForceRemove clears the charges - at exactly 2 (32921: 42569,
      Equal, 2). 592 of the 610 type-59 conditions name a Spell4Aura id.
      The count is `:aura_stacks` (`%{spell4_id => stacks}`, `Spell.Unit`);
      without it, a spell listed in `:auras` counts 1.
    * 19 TradeSkillProfession ("You must have the correct tradeskill tier") -
      `objectId` is a TradeskillTier row; the unit's tier in that row's
      tradeskill (`:tradeskills`, `%{tradeskill_id => tier}`, 0 without it) is
      compared with the row's tier, as the client does; `value` isn't read (the
      harvest nodes use ">= tier"). NexusForever names the type but has no check.
    * 179 - the unit's Creature2Difficulty id compared with `objectId`
      (NexusForever "Unknown179"). Prerequisites of this type test exactly the
      ids 1-12 of Creature2Difficulty, and they gate creature auto-attack damage
      (e.g. "[AUTO-ATTACK](ct) Yeti": 0.55 scaling below difficulty 6, 0.8
      above 7). Players have no difficulty, so it never holds for them.
    * 117 PublicEvent - the public event `objectId` is one the client knows (the
      player is in it: `:public_events`, a set of event ids); NotEqual: it isn't.
      The client's function (WildStar64.exe FUN_1404a0540) looks the event up and
      reads no value; any other comparison is false.
    * 118 PublicEventObjective - the status of the objective `objectId` equals
      (NotEqual: differs from) `value` (0 Inactive, 1 Active, 2 Succeeded,
      3 Failed: the client's PublicEventStatus constants). An objective the
      client doesn't know, or of an event that isn't active, reads as 0
      (FUN_1404a0590). `:public_event_objectives` maps objective id to status
      for the active events the player is in (`Zone.PublicEvents.unit_view/2`);
      a unit without the keys is in no event. The data: 2,392 of 2,422
      conditions name an objective in `objectId`; `value` is 1 in 1,689 rows and
      2 in 658.
    * 120 PublicEventTeam - the player is in the public event `objectId`, the
      event is active, and the team it joined (`:public_event_teams`, event id
      => PublicEventTeam id from its ServerPublicEventStart) is `value`; a
      `value` of 0 asks only for the active event. NotEqual negates; any other
      comparison is false. The client's function (FUN_1404a0760) compares
      `value` with the event object's vtable +0x170, the slot its Lua
      `PublicEvent:GetJoinedTeam` (0x140689f20) returns; the values in the data
      (1, 2, 3, 4, 5, 8, 9) are PublicEventTeam ids (1 Public Team, 4 Exiles,
      5 Dominion, 8 Attacker, 9 Defender). Gargantua's Lethargic (Spell4 82929)
      persists while 38825 holds: event 852 on team 1, in combat.
      119 and 200 are decoded in the registry but stay unhandled: what the
      client's objective objects return for them is not known.
    * 14 ItemOnCharacter ("Inventory requirement not met") - the item `value` is on the
      character (Equal) or is not (NotEqual); any other comparison is false. The
      client's function (WildStar64.exe 0x14049d200, vtable slot 0x128 of the
      manager) calls its inventory's `FUN_1403ac590(inventory, 0x303, item)`, which
      scans the item containers selected by the flags (0x303: the first two
      containers and containers 8 and 9) for the item id and answers a bool, and
      reads `objectId` nowhere (it is 0 in the rows, `value` the item: 81325, 40685,
      ...). NexusForever names it and has no check. The server reads the equipped items
      and the bags (`:items`, or the unit's `:character_id`, whose saved inventory is
      loaded when a condition of this type is evaluated); the bank is not counted.
    * 22, 23, 33, 34, 35, 36 QuestObjective0 to QuestObjective5 ("Quest objective
      requirements not met") - the progress of objective 0 to 5 of the quest `objectId`,
      compared with `value` by any comparison. The client's function (0x14049f4d0, slot
      0x408, the selector 0 to 5 passed by the switch cases 0x16, 0x17, 0x21-0x24) looks
      the quest up, takes the objective's goal if the quest is Completed (state 3,
      FUN_140551840) and its progress otherwise (FUN_1406113b0), 0 for a quest the
      player does not have, and runs the generic compare. The data agrees: type 23
      has 379 conditions, `value` 0 to 5, 291 of them Equal. Needs the quest log
      (`:quests`).
    * 26 InSubZone ("Incorrect zone") - the player is in WorldZone `value` or in a zone
      inside it (Equal), or is not (NotEqual); `objectId` is 0 in every row. The client's
      function (0x14049e680, slot 0x2a0) calls FUN_1403c92e0(value): true when the current
      zone id (client state +0x74ec) is `value`, else it walks the current WorldZone row's
      parent (field 2, `parentZoneId`) up until it meets `value`. Any other comparison is
      false. The zone is the unit's `:world_zone_id` (ClientZoneChange's zone, set by the zone
      instance); the parent chain is `BezgelorData.Store` `:zones` `parent_zone_id`.
      NexusForever names the type and has no check.
    * 37 RandomPercent ("Random check: Failed") - a roll of 1 to 100 compared with `value`
      (the 117 rows are all comparison 6, "<=": a `value`% chance). The client (case 0x25 of
      the switch) draws a double from its random source, multiplies it by the constant
      -100.0 (0x140b7a280) and compares `1 - (int)` of that, which is 1 to 100, with
      `value`. The roll is `:random_roll` on the unit (tests), else uniform. NexusForever
      names it and has no check.
    * 68 QuestObjective ("Quest objective requirement not met") - objective `value` (an
      index) of the quest `objectId` is complete (Equal) or not (NotEqual); any other
      comparison is false. The client's function (0x14049f460, slot 0x400) looks the quest up
      and asks FUN_1405510d0(quest, index): true for a Completed quest, else the objective's
      bit in the quest's progress record; no quest, or an index past the objectives, is false.
      2,132 conditions, `value` 0 to 5, 1,431 Equal and 701 NotEqual. Needs the quest log
      (`:quests`).
    * 102 SpellEffect102 ("Spell effect requirements not met") - the unit has the spell
      effect `objectId` active (Equal) or has not (NotEqual); any other comparison is false.
      The client's function (case 0x66, FUN_1404a4fe0) walks the unit's list at +0x15d0 and
      compares each entry's id (vtable +0x30) with `objectId`; `value` isn't read. The
      ids are Spell4Effects ids, not Spell4 ids: 226 of the 290 distinct `objectId`s are
      Spell4Effects rows, only 34 are Spell4 ids (chance overlap in the low range), and
      where `value` is set it is the effect's own spell (row 5671: objectId 45137, a Spell4Effects
      row of Spell4 27173, `value` 27173). The server reads "the unit is under the effect's
      Spell4" (`:auras`), so an instant effect is never active.
    * 27 InTriggerVolume, 69 ChallengeRequirement and 160 Challenge160
      stay unhandled (see the registry entries): 27's slot in the client's manager is an
      empty stub that returns 0 (0x140001ba0) and 224 of the 318 distinct values name no
      WorldLocation2 row, so there is no volume table to test; 69 and 160 read fields of the
      client's challenge objects (+0x30 and +0x14, FUN_14048d530 / FUN_14049fbe0) whose meaning
      is not known.
    * 40 Health ("Incorrect health") - the unit's health as a percentage of its maximum,
      compared with `value` by any comparison (`objectId` is 0 in all 406 rows). The client's
      function (FUN_1404a4d90, case 0x28 of the switch) calls the unit's vtable slots +0x40
      (health) and +0x48 (maximum health), forms `health * 100.0 / maximum` as a float
      (the constant at 0x140b7a0dc is 100.0) and runs the float compare FUN_1404a2010
      (the same comparison meanings as the integer one). A unit with no maximum has no
      percentage: only NotEqual holds, as a NaN compares. Spell 60902 (Medic Transfusion -
      Transfer) lasts while 24396 holds: health >= 30%. NexusForever names the type
      (`Health`) and has no check.
    * 133 Item2Family, 134 Item2Category and 137 item level (the item's power level)
      on a unit that carries an `:item` - the achievements for salvaging items of
      some family, category and level hold such a prerequisite as their objective.
      NexusForever names none of them.
    * 60 the unit's stacks of the aura Spell4 `objectId` that the other unit (`met?/3`)
      put on it, compared with `value` (stacks < 2, = 2, ...). Only that caster's
      applications count. With no other unit, Equal fails and NotEqual holds.
    * 108 PositionalRequirement - where the other unit (`met?/3`) stands round the unit:
      the PositionalRequirement row `objectId` (`angleCenter`, `angleRange`, degrees;
      `flags` bit 0 measures the unit round the other unit instead). The bearing is
      `atan2(ref.x - pos.x, ref.z - pos.z) - ref yaw`; it holds within `angleRange / 2`
      of `angleCenter`. Equal holds inside, NotEqual outside; with no other unit or no
      row, Equal fails and NotEqual holds.
    * 39 IsPlayer ("Incorrect player"), 56 CCState, 77 AnyCCState and 95 Distance, read
      from the client's switch (WildStar64.exe 0x1404a2100). 39 (case 0x27) compares the
      unit's type field (+0x80) with 0x14, the Player entity type (NexusForever
      `EntityType.Player`, 20). 56 (case 0x38) asks whether the unit's slot for CC state
      `value` (+0x2d8 + value * 16, 28 slots) is set: the unit is under that crowd control.
      77 (case 0x4d) asks the same of any of the 28 slots. For the three, Equal is the
      answer, NotEqual its negation, any other comparison false (the shared tail at
      0x1404a22ec); `objectId` is not read. 95 (case 0x5f) takes the squared distance
      between the unit and the other unit (`met?/3`; positions at +0x11e0), truncated to
      an integer, and compares it with `value * value` by any comparison (FUN_1404a2090);
      with no other unit only NotEqual holds. The AMP tooltips agree: No Remorse's "Snared
      Foes" is 56 with `value` 21 (Snare), Entrapment's "Snared or Rooted" 21 or 2 (Root),
      Empowered Attacks' "a Taunted foe" 13; Overpower's "under the effects of any CC" is
      77; Sunder's "on a player" 39; True Sight's "beyond 15m" and "15-25m" are 95 with
      ">= 15" and "< 25".
  """

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.Vital

  require Logger

  @type_level 1
  @type_item_on_character 14
  @type_quest_objective_progress [22, 23, 33, 34, 35, 36]
  @type_in_sub_zone 26
  @type_random_percent 37
  @type_quest_objective 68
  @type_spell_effect 102
  @type_tradeskill_profession 19
  @type_race 2
  @type_class 3
  @type_quest_state 6
  @type_objective_active 43
  @type_other_prerequisite 11
  @type_achievement_state 7
  @type_path 52
  @type_world 109
  @type_base_faction 250
  @type_purchased_title 288
  @type_under_spell 15
  @type_spell_obj 129
  @type_spell_obj_by_other 130
  @type_in_target_group 44
  @type_node_faction 4
  # Faction2 "Harvesting Nodes", the parent of the node factions.
  @harvesting_nodes 841
  @faction_group 3
  @type_in_combat 28
  @type_unknown50 50
  @type_unknown64 64
  @type_stealth 116
  @type_public_event 117
  @type_public_event_objective 118
  @type_public_event_team 120
  @type_faction 243
  @type_vital 73
  @type_spell_base_id 214
  @type_action_set_spell_base 221
  @type_creature_difficulty 179
  @type_item_family 133
  @type_item_category 134
  @type_item_level 137
  @type_health 40
  @type_spell_stack 59
  @type_spell_stack_both 280
  @type_spell_stack_by_other 60
  @type_positional 108
  @type_eldan_augmentation 227
  @type_death_state 12
  @type_unit_faction 4
  @type_reputation 5
  @type_item_in_inventory 246
  @type_location_distance 16
  @type_primal_matrix_node 292
  @type_group_near 30
  @type_holdout_participant 127
  @type_holdout_running 154
  @type_holdout_wave 153
  @type_holdout_mode 126
  @type_schedule 49
  @type_loyalty 270
  @type_account_currency 293
  @type_action_set 239
  @type_faction_within 128
  @type_effect_type 105
  @type_any_player 147
  @type_combat_result 142
  @type_rallied 193
  @type_realm 189
  @type_under_spell_hidden 47
  @type_spell_stack_hidden 76
  @type_base_level 177
  @type_entitlement_held 226
  @type_spell_type_active 93
  @type_challenge_completions 124
  @effect_stealth 83
  @type_rating_warplot 255
  @type_rating_battleground 254
  @type_rating_arena_5v5 253
  @type_rating_arena_3v3 252
  @type_rating_arena_2v2 251
  @type_warparty_rating 230
  @type_warparty_permission 188
  @type_guild_perk 185
  @type_scavenger_hunt_unit 171
  @type_has_residence 241
  @type_is_self 63
  @type_can_scan 62
  @type_dueling 204
  @type_is_pet 266
  @type_warplot_plug_tier 187
  @type_ground_mount_allowed 194
  @type_hoverboard_allowed 195
  @type_account_mode 268
  @type_test_realm 289
  @type_test_map_volume 219
  @type_one_in_three 271
  @type_evading 48
  @type_threat_rank 285
  @type_all_guild_group 203
  @type_both_in_volume 276
  @type_spell_stack_hidden_both 278
  @type_under_spell_both 277
  @type_shield_value 216
  @type_login_days 286
  @type_warplot_upgrade 234
  @type_schematic_level 21
  @type_tradeskill_known 228
  @type_group_raid 267
  @type_event_objective_spawn 122
  @type_event_virtual_items 248
  @type_achievement_object 223
  @type_resource_value 55
  @type_recent_event 92
  @type_positional_other 159
  @type_item_in_slot 178
  @type_group_leader 42
  @type_tradeskill_talent 175
  @type_item_microchip 139
  @type_countdown_state 269
  @type_has_bind_point 244
  @type_world_prime_level 291
  @type_residence_plug_use 260
  @type_residence_neighbour 186
  @type_residence_owner 182
  @type_hub_economy 150
  @type_hub_quality_of_life 151
  @type_hub_security 152
  @type_bonus_tier_points 235
  @type_bonus_amp_points 237
  @type_level_tier_points 224
  @type_level_amp_points 225
  @type_falling 281
  @type_pet_of 88
  @type_aura_both 279
  @type_in_guild 183
  @type_not_only 295
  @type_self_crafted_weapon 145
  @type_entity_type 82
  @type_effect_group 104
  @type_entitlement_count 273
  @type_live_event 167
  @type_time_of_day 29
  @type_unit_property 115
  @type_hazard_meter 113
  @type_hazard_band 112
  @type_path_missions_done 61
  @type_challenge_count 160
  @type_episode 9
  @type_item_tradeskill_tier 146
  @type_item_type 135
  @type_on_platform 90
  @type_item_quality 136
  @type_active_csi 170
  @type_public_event_checklist_bits 200
  @type_public_event_objective_percent 162
  @type_other_in_group 106
  @type_public_event_running 199
  @type_pvp_flagged 217
  @type_plane 232
  @type_hazard 111
  @type_settler_infrastructure 148
  @type_zone_explored 41
  @type_world_event 18
  @type_any_cc 77
  @type_on_taxi 85
  @type_world_type 240
  @type_challenge_checklist 176
  @type_challenge_tier 70
  @type_mounted 84
  @type_party_size 20
  @type_shield_percent 215
  @type_path_episode 53
  @type_in_location 141
  @type_item_proficiency 8
  @type_item_equipped 13
  @type_level_vs_other 131
  @type_vital_vs_vital 114
  @type_health_amount 80
  @type_moving 87
  @type_quest_checklist 94
  @type_pet_flair 190
  @type_path_mission 54
  @type_creature_near 31
  @type_amp_unlocked 231
  @type_challenge_active 69
  @type_challenge_unlocked 74
  @type_dye_known 245
  @type_costume_item 275
  @type_path_mission_done 67
  @type_path_mission_state 155
  @type_public_event_count 123
  @type_vital_percent 71
  @type_challenge_cooldown 125
  @type_path_level 91
  @type_item_count 51
  @type_path_checklist 107
  @type_event_checklist 119
  @type_achievement_bit 201
  @type_vehicle 83
  @type_unit_race 196
  @type_gender 10
  @type_datacube 218
  @type_other_distance 95
  @type_path_mission_count 110
  @type_ability_tier 233
  @type_path_mission_bit 220
  @type_phase_seen 24
  @type_phase_seen_too 25
  @type_combat_state 149
  @type_creature 38
  @type_is_player 39
  @type_cc_state 56
  @type_jumping 86
  @type_spell_effect_by_other 103
  @type_difficulty 143
  @type_casting 191
  @type_prime_level 290

  # Types with a rule below that the list of names does not hold (a damage or proxy row's target
  # prerequisite is only checked for a handled type, `handled?/1`).
  @handled_by_number [21, 42, 47, 48, 55, 62, 63, 76, 82, 88, 92, 93, 104, 105, 112, 122, 124, 128, 139, 142, 145, 147,
                      159, 171, 175, 177, 178, 182, 183, 185, 186, 187, 189, 193, 203, 204, 216, 219, 223, 224, 225,
                      226, 228, 234, 235, 237, 239, 241, 244, 248, 260, 266, 267, 268, 269, 271, 276, 277, 278, 279,
                      280, 281, 285, 286, 288, 289, 291, 293, 295]
  # The client's CC state slots (0x1404a2100 cases 0x38 and 0x4d: 28 of them).
  @cc_state_slots 28
  # NexusForever EntityType.Player, the unit type field the client compares (case 0x27).
  @entity_type_player 20
  @type_has_residence 241
  @type_dueling 204
  @type_is_pet 266
  @type_residence_owner 182
  @type_residence_plug_use 260
  @type_residence_neighbour 186
  @type_scavenger_hunt_unit 171

  # Every type with a rule below (the semantic registry's consumers list,
  # apps/bezgelor_data/priv/semantics/prerequisites.json, names this module for them).
  @handled_types Enum.sort([
                   @type_level,
                   @type_race,
                   @type_class,
                   @type_quest_state,
                   @type_objective_active,
                   @type_achievement_state,
                   @type_other_prerequisite,
                   @type_under_spell,
                   @type_spell_obj,
                   @type_spell_obj_by_other,
                   @type_tradeskill_profession,
                   @type_in_target_group,
                   @type_in_combat,
                   @type_unknown50,
                   @type_path,
                   @type_unknown64,
                   @type_vital,
                   @type_world,
                   @type_stealth,
                   @type_public_event,
                   @type_public_event_objective,
                   @type_public_event_team,
                   @type_item_family,
                   @type_item_category,
                   @type_item_level,
                   @type_health,
                   @type_creature_difficulty,
                   @type_spell_base_id,
                   @type_action_set_spell_base,
                   @type_faction,
                   @type_base_faction,
                   @type_spell_stack,
                   @type_spell_stack_by_other,
                   @type_positional,
                   @type_item_on_character,
                   @type_in_sub_zone,
                   @type_random_percent,
                   @type_quest_objective,
                   @type_spell_effect,
                   @type_eldan_augmentation,
                   @type_death_state,
                   @type_unit_faction,
                   @type_reputation,
                   @type_item_in_inventory,
                   @type_location_distance,
                   @type_primal_matrix_node,
                   @type_group_near,
                   @type_holdout_participant,
                   @type_holdout_running,
                   @type_holdout_wave,
                   @type_holdout_mode,
                   @type_schedule,
                   @type_loyalty,
                   @type_rating_warplot,
                   @type_rating_battleground,
                   @type_rating_arena_5v5,
                   @type_rating_arena_3v3,
                   @type_rating_arena_2v2,
                   @type_warparty_rating,
                   @type_warparty_permission,
                   @type_entitlement_count,
                   @type_live_event,
                   @type_time_of_day,
                   @type_unit_property,
                   @type_hazard_meter,
                   @type_path_missions_done,
                   @type_challenge_count,
                   @type_episode,
                   @type_item_tradeskill_tier,
                   @type_item_type,
                   @type_on_platform,
                   @type_item_quality,
                   @type_active_csi,
                   @type_public_event_checklist_bits,
                   @type_public_event_objective_percent,
                   @type_other_in_group,
                   @type_public_event_running,
                   @type_pvp_flagged,
                   @type_plane,
                   @type_hazard,
                   @type_settler_infrastructure,
                   @type_zone_explored,
                   @type_world_event,
                   @type_any_cc,
                   @type_on_taxi,
                   @type_world_type,
                   @type_challenge_checklist,
                   @type_challenge_tier,
                   @type_mounted,
                   @type_party_size,
                   @type_shield_percent,
                   @type_path_episode,
                   @type_in_location,
                   @type_item_proficiency,
                   @type_item_equipped,
                   @type_level_vs_other,
                   @type_vital_vs_vital,
                   @type_health_amount,
                   @type_moving,
                   @type_quest_checklist,
                   @type_pet_flair,
                   @type_path_mission,
                   @type_creature_near,
                   @type_amp_unlocked,
                   @type_challenge_active,
                   @type_challenge_unlocked,
                   @type_dye_known,
                   @type_costume_item,
                   @type_path_mission_done,
                   @type_path_mission_state,
                   @type_public_event_count,
                   @type_vital_percent,
                   @type_challenge_cooldown,
                   @type_path_level,
                   @type_item_count,
                   @type_path_checklist,
                   @type_event_checklist,
                   @type_achievement_bit,
                   @type_vehicle,
                   @type_unit_race,
                   @type_gender,
                   @type_datacube,
                   @type_other_distance,
                   @type_path_mission_count,
                   @type_ability_tier,
                   @type_path_mission_bit,
                   @type_phase_seen,
                   @type_phase_seen_too,
                   @type_combat_state,
                   @type_creature,
                   @type_is_player,
                   @type_cc_state,
                   @type_jumping,
                   @type_spell_effect_by_other,
                   @type_difficulty,
                   @type_casting,
                   @type_prime_level,
                   @type_has_residence,
                   @type_dueling,
                   @type_is_pet,
                   @type_residence_owner,
                   @type_residence_neighbour,
                   @type_residence_plug_use,
                   @type_scavenger_hunt_unit
                 ] ++ @type_quest_objective_progress ++ @handled_by_number)

  # PrerequisiteComparison as the client's evaluator reads it (WildStar64.exe
  # 1.7.8.16042, FUN_1404a2090 and its float twin FUN_1404a2010, called as
  # compare(comparison, actual, value)): 3 is "greater than" and 4 "greater than
  # or equal", 5 "less than" and 6 "less than or equal". NexusForever's enum
  # names 3 and 4 the other way round, and 5 and 6 likewise; the data agrees
  # with the client (116 level conditions "4, 50" would be unreachable at the
  # level cap read as "> 50"). See apps/bezgelor_data/priv/semantics/prerequisites.json.
  # The CC state slots the game keeps (28), and the unit type of a player (20).
  @cc_state_slots 28
  @entity_type_player 20
  @equal 1
  @not_equal 2
  @greater 3
  @greater_or_equal 4
  @less 5
  @less_or_equal 6

  @eval_and 0
  @eval_or 1

  @doc "Does `unit` meet prerequisite `id`? 0 (no prerequisite) always does."
  @spec met?(non_neg_integer() | nil, map()) :: boolean()
  def met?(id, _unit) when id in [0, nil], do: true

  def met?(id, unit) do
    evaluate(id, unit)
  end

  @doc """
  Does `unit` meet prerequisite `id`, checked against `other` (the caster of the spell the check
  is for)? The types that compare two units (130) read `other`; the rest are as `met?/2`.
  """
  @spec met?(non_neg_integer() | nil, map(), map() | nil) :: boolean()
  def met?(id, unit, %{guid: guid} = other) do
    unit
    |> Map.put(:prerequisite_other, guid)
    |> Map.put(:prerequisite_other_unit, Map.take(other, [:position, :rotation, :type, :checklist_index, :level, :character_id, :active_csi, :challenges, :scannable, :scan_reward_flags, :auras, :aura_stacks, :residence_id, :achievement_bits, :public_event_objectives, :warplot_upgrade_cost, :threat_table]))
    |> then(&met?(id, &1))
  end
  def met?(id, unit, _other), do: met?(id, unit)

  @doc """
  Does every condition of prerequisite `id` have a rule here, through the entries an
  OtherPrerequisite (11) condition names? False for an unknown id. A damage or proxy row's
  target prerequisite is only checked when it does (`Spell.Caster`): those rows landed
  unconditionally before, so a condition with no rule keeps them landing rather than stopping
  them (`met?/2` itself reads such a condition as false).
  """
  @spec handled?(non_neg_integer() | nil) :: boolean()
  def handled?(id), do: handled?(id, 0)

  # Nesting is shallow in the data; the depth guard only stops a cycle.
  defp handled?(id, depth) when is_integer(id) and id > 0 and depth < 8 do
    case Store.get_prerequisite(id) do
      {:ok, entry} ->
        Enum.all?(0..2, fn i ->
          case Map.get(entry, :"prerequisiteTypeId#{i}", 0) do
            0 -> true
            @type_other_prerequisite -> handled?(Map.get(entry, :"objectId#{i}", 0), depth + 1)
            @type_node_faction -> node_faction?(Map.get(entry, :"value#{i}", 0))
            type -> type in @handled_types
          end
        end)

      _ ->
        false
    end
  end

  defp handled?(_id, _depth), do: false

  defp evaluate(id, unit) do
    case Store.get_prerequisite(id) do
      {:ok, entry} ->
        conditions =
          for i <- 0..2,
              type = Map.get(entry, :"prerequisiteTypeId#{i}", 0),
              type != 0,
              do:
                {type, Map.get(entry, :"prerequisiteComparisonId#{i}", 0),
                 Map.get(entry, :"objectId#{i}", 0), Map.get(entry, :"value#{i}", 0)}

        # The client reads only bit 0 of flags (FUN_1404a1ca0): clear AND, set OR.
        case Bitwise.band(Map.get(entry, :flags, 0), 1) do
          @eval_and -> Enum.all?(conditions, &(condition_met?(&1, unit) == true))
          @eval_or -> Enum.any?(conditions, &(condition_met?(&1, unit) == true))
        end

      :error ->
        false
    end
  end

  @doc """
  The conditions of entry `id` with what each evaluates to for `unit`: `true`,
  `false`, or `:unhandled` (a type or comparison this module has no rule for,
  or a handled type whose data the unit doesn't carry). `met?/2` reads
  `:unhandled` as false. Used by the semantic registry's generalisation test
  (docs/design/semantic-registry.md) to find rows the evaluator falls through on.
  Returns `:error` for an unknown id.
  """
  @spec trace(non_neg_integer(), map()) ::
          {:ok, non_neg_integer(), [{tuple(), boolean() | :unhandled}]} | :error
  def trace(id, unit) do
    case Store.get_prerequisite(id) do
      {:ok, entry} ->
        conditions =
          for i <- 0..2,
              type = Map.get(entry, :"prerequisiteTypeId#{i}", 0),
              type != 0,
              do:
                {type, Map.get(entry, :"prerequisiteComparisonId#{i}", 0),
                 Map.get(entry, :"objectId#{i}", 0), Map.get(entry, :"value#{i}", 0)}

        {:ok, Map.get(entry, :flags, 0), Enum.map(conditions, &{&1, condition_met?(&1, unit)})}

      :error ->
        :error
    end
  end

  @doc """
  The unit keys the clauses above read, as `%{required: keys, optional: keys}`:
  `required` are the keys a clause pattern-matches (a unit without one falls
  through to `:unhandled`), `optional` the keys read with a default. Kept
  beside the clauses and checked against them by a test, so a clause that asks
  for a key the player unit does not provide fails the build's tests; every
  required key is on `BezgelorWorld.Spell.Unit.player_facts/2`'s player unit.
  """
  @spec read_keys() :: %{required: [atom()], optional: [atom()]}
  def read_keys do
    %{
      required: [
        :level,
        :race,
        :class,
        :quests,
        :achievements,
        :titles,
        :world_id,
        :world_zone_id,
        :path,
        :item
      ],
      optional: [
        :abilities,
        :action_set,
        :amps,
        :amp_ids,
        :auras,
        :aura_stacks,
        :aura_casters,
        :aura_caster_stacks,
        :prerequisite_other_unit,
        :position,
        :rotation,
        :prerequisite_other,
        :class,
        :vitals,
        :tradeskills,
        :in_combat?,
        :stealthed?,
        :public_events,
        :public_event_objectives,
        :public_event_teams,
        :creature_difficulty,
        :creature_id,
        :faction,
        :health,
        :max_health,
        :items,
        :character_id,
        :random_roll,
        :primal_matrix,
        :holdouts,
        :loyalty,
        :pvp_ratings,
        :entitlements,
        :live_events,
        :game_hour,
        :properties,
        :platform,
        :active_csi,
        :public_event_objective_percents,
        :pvp_flags,
        :planes_visible,
        :hazards,
        :settler_infrastructures,
        :zone_map,
        :world_events,
        :taxi,
        :mount,
        :party_size,
        :equipped_items,
        :moving?,
        :alive?,
        :type,
        :cc_states,
        :jumping?,
        :casting?,
        :world_difficulty,
        :prime_level,
        :reputation,
        :checklist_index,
        :pet_flairs,
        :path_missions,
        :path_episode,
        :path_ended_holdouts,
        :creature_near,
        :unlocked_amps,
        :challenges,
        :account_id,
        :public_event_objective_counts,
        :path_level,
        :item_counts,
        :public_event_checklists,
        :achievement_bits,
        :vehicle,
        :sex,
        :datacubes,
        :ability_tiers,
        :phases_visible,
        :entity_type,
        :dueling?,
        :zone_residence,
        :hunt_units
      ]
    }
  end

  @doc """
  Records the world's difficulty (0 normal, 1 veteran) and prime level for the conditions of
  types 143 and 290, in the zone process (they belong to the world, not to a
  unit). A unit's own `:world_difficulty` / `:prime_level` win (tests).
  """
  # Process dictionary: one zone per process; pass the zone state if casts leave it.
  @spec put_world(map() | nil) :: :ok
  def put_world(instance) do
    instance = instance || %{}
    Process.put(:prerequisite_world_difficulty, instance[:difficulty] || 0)
    Process.put(:prerequisite_prime_level, instance[:prime_level] || 0)
    :ok
  end

  defp world_fact(unit, key, pkey), do: Map.get(unit, key) || Process.get(pkey, 0)

  @doc "The prerequisite types this module has a rule for."
  @spec handled_types() :: [pos_integer()]
  def handled_types, do: @handled_types

  # Faction (4) on a gathering node (the moduledoc); any other faction value is unhandled.
  defp condition_met?({@type_node_faction, comparison, _object_id, value}, unit) do
    if node_faction?(value),
      do: compare_value(comparison, Map.get(unit, :faction), value),
      else: :unhandled
  end

  # InTargetGroup (44): the unit's Creature2 in TargetGroup `value`, or its faction in a faction
  # group (the moduledoc). A player is in none of the creature groups.
  defp condition_met?({@type_in_target_group, comparison, _object_id, group}, unit) do
    in_group? = in_target_group?(unit, group)

    case comparison do
      @equal -> in_group?
      @not_equal -> not in_group?
      _ -> :unhandled
    end
  end

  defp condition_met?({@type_spell_base_id, comparison, object_id, _value}, unit),
    do: compare_membership(comparison, object_id, Map.get(unit, :abilities, []))

  defp condition_met?({@type_action_set_spell_base, comparison, object_id, _value}, unit),
    do: compare_membership(comparison, object_id, Map.get(unit, :action_set, []))

  defp condition_met?({@type_vital, comparison, vital, value}, unit),
    do: compare_value(comparison, Vital.value(unit, vital), value)

  defp condition_met?({@type_under_spell, comparison, _object_id, spell4_id}, unit),
    do: compare_membership(comparison, spell4_id, Map.get(unit, :auras, []))

  # SpellObj (129): the unit has an active spell in Spell4Group `objectId`.
  # The client (WildStar64.exe 0x1404a2b5a, case 129 of the switch at
  # 0x1404a2100) walks the unit's spell list (+0x15c8) and asks the spell
  # table (vtable +0x38) whether each spell is in group `objectId`; Equal is
  # "one is", NotEqual "none is"; `value` isn't read. Sprint's speed rows
  # 22421 / 22422 test group 539, which holds only "Item Special - Sprinter"
  # 52950 (list 1317): +50% without it, +65% with it.
  defp condition_met?({@type_spell_obj, comparison, group, _value}, unit) do
    in_group? = Enum.any?(Map.get(unit, :auras, []), &(group in Store.get_spell4_groups(&1)))

    case comparison do
      @equal -> in_group?
      @not_equal -> not in_group?
      _ -> :unhandled
    end
  end

  # Spell130: a spell of group `objectId` on the unit that the other unit cast (the moduledoc).
  defp condition_met?({@type_spell_obj_by_other, comparison, group, _value}, unit) do
    other = Map.get(unit, :prerequisite_other)

    cast_by_other? =
      other != nil and
        Enum.any?(Map.get(unit, :aura_casters) || [], fn {spell4_id, caster} ->
          caster == other and group in Store.get_spell4_groups(spell4_id)
        end)

    case comparison do
      @equal -> cast_by_other?
      @not_equal -> not cast_by_other?
      _ -> :unhandled
    end
  end

  # Unknown50 (NexusForever's name): every use names a Spell4 (Spell Surge's
  # 20118 "not 47439", Stealth's 16152/16153 the AMP 59389); read as
  # UnderSpell (designed).
  defp condition_met?({@type_unknown50, comparison, _object_id, spell4_id}, unit),
    do:
      compare_membership(
        comparison,
        spell4_id,
        Map.get(unit, :auras, []) ++ Map.get(unit, :amps, [])
      )

  # EldanAugmentation227: the AMP `objectId` (an EldanAugmentation id) is among the unit's
  # active AMPs (`:amp_ids`); see the moduledoc for the client's function.
  defp condition_met?({@type_eldan_augmentation, comparison, amp_id, _value}, unit),
    do: compare_membership(comparison, amp_id, Map.get(unit, :amp_ids) || [])

  # 241: the player owns a house (the housing portal's Report Home, the house
  # account items). A lookup in the database; only casts and items name it.
  defp condition_met?({@type_has_residence, comparison, _object_id, _value}, unit) do
    case Map.get(unit, :character_id) do
      cid when is_integer(cid) -> yes_no(comparison, BezgelorWorld.Housing.residence_of(cid) != nil)
      _ -> false
    end
  end

  # 204: the player is in an active duel (blows land). Not a player: nothing holds.
  defp condition_met?({@type_dueling, comparison, _object_id, _value}, unit),
    do: is_integer(Map.get(unit, :character_id)) and yes_no(comparison, Map.get(unit, :dueling?) == true)

  # 266: the unit is a pet (entity type 24 or 25).
  defp condition_met?({@type_is_pet, comparison, _object_id, _value}, unit),
    do: yes_no(comparison, Map.get(unit, :entity_type) in [24, 25])

  # 182, 186 and 260 ask about the player and the residence the other unit (a
  # house, plug or decor) belongs to, as the housing zone holds it
  # (`:zone_residence`): no database in the zone's evaluation. 182 and 260: the
  # player owns it (260 is plug use; the game also lets others use some plugs by
  # the plug's flags and the house's privacy, not followed here). 186: the
  # player is its neighbour or roommate. Not a player, or no residence: nothing
  # holds.
  defp condition_met?({type, comparison, _object_id, _value}, unit)
       when type in [@type_residence_owner, @type_residence_neighbour, @type_residence_plug_use] do
    case other_residence(unit) do
      {%{neighbours: neighbours}, cid} when type == @type_residence_neighbour ->
        yes_no(comparison, Map.has_key?(neighbours, cid))

      {%{owner_id: owner}, cid} ->
        yes_no(comparison, owner == cid)

      nil ->
        false
    end
  end

  # 171 scavenger hunt unit: the other unit is one of the clue units of the player's started
  # Explorer scavenger hunts (the ServerPathExplorerScavengerHuntClueAddUnitList lists, until the clue
  # is removed). Its Creature2 rows (all hunt targets) use it for their highlighted anim state.
  defp condition_met?({@type_scavenger_hunt_unit, comparison, _object_id, _value}, unit) do
    held? = MapSet.member?(Map.get(unit, :hunt_units) || MapSet.new(), Map.get(unit, :prerequisite_other))
    compare_value(comparison, held?, true)
  end

  # Spell59: the unit's stack count of the aura Spell4 `objectId` compared
  # with `value` (the moduledoc's evidence: Discharge's 33154 / 32921 on
  # Power Charge 42569, stacks < 2 to add one, Equal 2 to spend them).
  # :aura_stacks is the count; without it a listed aura counts 1 (an
  # unstacked aura and a unit the zone hasn't given the map to).
  # 60: the unit's stacks of aura `spell4_id` that the other unit put on it (the moduledoc).
  defp condition_met?({@type_spell_stack_by_other, comparison, spell4_id, value}, unit) do
    case Map.get(unit, :prerequisite_other) do
      nil when comparison == @not_equal ->
        true

      nil ->
        false

      other ->
        stacks = Map.get(Map.get(unit, :aura_caster_stacks) || %{}, {spell4_id, other}, 0)
        compare_value(comparison, stacks, value)
    end
  end

  # PositionalRequirement (108): the other unit round the unit (the moduledoc).
  defp condition_met?({@type_positional, comparison, object_id, _value}, unit) do
    case {comparison, positioned?(unit, Map.get(unit, :prerequisite_other_unit), object_id)} do
      {@equal, inside?} -> inside? == true
      {@not_equal, inside?} -> inside? != true
      _ -> :unhandled
    end
  end

  # IsPlayer (39), CCState (56): yes/no answers (the moduledoc).
  defp condition_met?({@type_is_player, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :type) == :player or Map.get(unit, :entity_type) == @entity_type_player)

  defp condition_met?({@type_cc_state, comparison, _object_id, state}, unit),
    do: equal_only(comparison, state in 0..(@cc_state_slots - 1) and state in (Map.get(unit, :cc_states) || []))

  defp condition_met?({@type_spell_stack, comparison, spell4_id, value}, unit) do
    stacks = Map.get(unit, :aura_stacks) || stacks_from_auras(unit)
    compare_value(comparison, Map.get(stacks, spell4_id, 0), value)
  end

  # 280 both stacks: type 59 holds for the unit and for the other unit (an AoE's target check).
  defp condition_met?({@type_spell_stack_both, comparison, spell4_id, value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit)

    other != nil and
      condition_met?({@type_spell_stack, comparison, spell4_id, value}, unit) == true and
      condition_met?({@type_spell_stack, comparison, spell4_id, value}, other) == true
  end

  # Unknown64: objectId a resource slot (0..7, Vital Resource0 = 5 + slot),
  # value the amount: Spell Surge's buff persists while Spell Power (slot 4)
  # is above 25 (36425). Designed reading.
  defp condition_met?({@type_unknown64, comparison, slot, value}, unit),
    do: compare_value(comparison, Vital.value(unit, 5 + slot), value)

  # Faction243 / BaseFaction250 (NexusForever names): the unit's faction
  # (Dominion 166, Exile 167) compared with the value. The Engineer's bots pick
  # their faction's model this way (30100 Dominion, 30101 Exile).
  defp condition_met?({type, comparison, _object_id, value}, unit)
       when type in [@type_faction, @type_base_faction],
       do: compare_value(comparison, Map.get(unit, :faction), value)

  # Stealth (116): the unit is (not) stealthed.
  defp condition_met?({@type_stealth, comparison, _object_id, _value}, unit) do
    stealthed? = Map.get(unit, :stealthed?, false)

    case comparison do
      @equal -> stealthed?
      @not_equal -> not stealthed?
      _ -> :unhandled
    end
  end

  # PublicEvent (117): the event is one the client knows (FUN_1404a0540 looks it
  # up and returns the result for Equal, its negation for NotEqual, 0 for any
  # other comparison; the value isn't read).
  defp condition_met?({@type_public_event, comparison, event_id, _value}, unit) do
    known? = Enum.member?(Map.get(unit, :public_events, []), event_id)

    case comparison do
      @equal -> known?
      @not_equal -> not known?
      _ -> false
    end
  end

  # PublicEventObjective (118): the objective's status (0 when its event isn't
  # known and active) against the value (FUN_1404a0590; PublicEventStatus 0
  # Inactive, 1 Active, 2 Succeeded, 3 Failed).
  defp condition_met?({@type_public_event_objective, comparison, objective_id, status}, unit) do
    actual = unit |> Map.get(:public_event_objectives, %{}) |> Map.get(objective_id, 0)

    case comparison do
      @equal -> actual == status
      @not_equal -> actual != status
      _ -> false
    end
  end

  # PublicEventTeam (120): FUN_1404a0760 looks the event up, requires it active
  # (event vtable +0x68), then holds when `value` is 0 or the joined team (event
  # vtable +0x170, Lua GetJoinedTeam) equals `value`; Equal returns that,
  # NotEqual its negation, any other comparison 0. `:public_event_teams` holds
  # only the active events the player is in, so a missing event reads as false.
  defp condition_met?({@type_public_event_team, comparison, event_id, team}, unit) do
    holds? =
      case unit |> Map.get(:public_event_teams, %{}) |> Map.get(event_id) do
        nil -> false
        joined -> team == 0 or joined == team
      end

    case comparison do
      @equal -> holds?
      @not_equal -> not holds?
      _ -> false
    end
  end

  defp condition_met?({@type_in_combat, comparison, _object_id, _value}, unit) do
    in_combat? = Map.get(unit, :in_combat?, false)

    case comparison do
      @equal -> in_combat?
      @not_equal -> not in_combat?
      _ -> :unhandled
    end
  end

  # Prerequisites about an item (the salvage achievements' objectives): the item is
  # on the unit as `:item`, a row of the items table
  defp condition_met?({@type_item_family, comparison, family, _value}, %{item: item}),
    do: compare_value(comparison, item.family_id, family)

  defp condition_met?({@type_item_category, comparison, category, _value}, %{item: item}),
    do: compare_value(comparison, item.category_id, category)

  defp condition_met?({@type_item_level, comparison, _object_id, value}, %{item: item}),
    do: compare_value(comparison, item.power_level || 0, value)

  # Health (40): the health percentage (FUN_1404a4d90) against `value`.
  defp condition_met?({@type_health, comparison, _object_id, value}, %{
         health: health,
         max_health: max
       })
       when is_number(health) and is_number(max) do
    # With no maximum the quotient is NaN (or infinite): ordered comparisons fail, "not equal" holds.
    if max > 0,
      do: compare_value(comparison, health * 100.0 / max, value),
      else: comparison == @not_equal
  end

  defp condition_met?({@type_creature_difficulty, comparison, difficulty, _value}, unit) do
    case Map.get(unit, :creature_difficulty) do
      nil -> false
      actual -> compare_value(comparison, actual, difficulty)
    end
  end

  # The client (FUN_14049f0f0) compares the player's tier in the row's
  # tradeskill (0 without it) with the TradeskillTier row's own tier; the
  # condition's `value` isn't read. A missing row fails.
  defp condition_met?({@type_tradeskill_profession, comparison, tier_id, _value}, unit) do
    known = Map.get(unit, :tradeskills, %{})

    case BezgelorData.Tradeskills.tier_row(tier_id) do
      %{tradeSkillId: ts, tier: tier} -> compare_value(comparison, Map.get(known, ts, 0), tier)
      nil -> false
    end
  end

  # ItemOnCharacter (14): the item `value` is equipped or in the bags.
  defp condition_met?({@type_item_on_character, comparison, _object_id, item_id}, unit) do
    case item_ids(unit) do
      nil ->
        :unhandled

      items ->
        has? = item_id in items

        case comparison do
          @equal -> has?
          @not_equal -> not has?
          _ -> false
        end
    end
  end

  # 94 ("Quest objective requirements not met"): the checklist bit of a non-player unit in
  # objective `value` of quest `objectId` of the player's log. The unit checked is the unit, or,
  # when the unit is a player, the other unit of the check; with no non-player unit, Equal fails
  # and NotEqual holds. The non-player unit's bit is its QuestChecklistIdx (`:checklist_index`).
  defp condition_met?({@type_quest_checklist, comparison, quest_id, index}, %{quests: log} = unit) do
    subject =
      if Map.get(unit, :type) == :player,
        do: Map.get(unit, :prerequisite_other_unit),
        else: unit

    checked? =
      case subject do
        %{type: type} when type != :player ->
          BezgelorWorld.Quest.QuestLog.unit_checked?(log, quest_id, index, Map.get(subject, :checklist_index))

        _ ->
          false
      end

    equal_only(comparison, checked?)
  end

  # 190 ("Pet flair requirement not met"): the player has PetFlair `objectId` (Equal) or not
  # (NotEqual). A flair of two unlock bits (unlockBitIndex01 set) counts
  # once both are unlocked; a flair is unlocked whole here. A unit that is no player fails.
  defp condition_met?({@type_pet_flair, comparison, flair_id, _value}, %{type: :player} = unit) do
    case pet_flair_ids(unit) do
      nil -> :unhandled
      ids -> equal_only(comparison, flair_id in ids)
    end
  end

  defp condition_met?({@type_pet_flair, _comparison, _flair_id, _value}, _unit), do: false

  # 54 ("You do not meet the player path mission requirement"): PathMission `value` in the player's
  # current episode. For most missions it is whether the mission is active (unlocked,
  # not completed: the flag its activation sets); for a Soldier (path 0), Assassinate, Demolition,
  # Rescue and SWAT (4-7) read state flag bit 0 (started) instead, and a Holdout (0) whether its
  # PathSoldierEvent (the mission's objectId) has ended since the path state was sent
  # (ServerPathSoldierHoldoutEnd), whatever the result
  # (`:path_ended_holdouts`). A mission the player does not have, or of another episode, is false.
  defp condition_met?({@type_path_mission, comparison, _object_id, mission_id}, %{path_missions: missions} = unit) do
    with %{} = row <- BezgelorData.Paths.mission(mission_id),
         true <- Map.get(row, :pathEpisodeId) == Map.get(unit, :path_episode),
         %{} = progress <- Map.get(missions, mission_id) do
      case {Map.get(unit, :path), Map.get(row, :pathMissionTypeEnum)} do
        {0, 0} -> equal_only(comparison, MapSet.member?(Map.get(unit, :path_ended_holdouts) || MapSet.new(), row.objectId))
        {0, type} when type in 4..7 -> equal_only(comparison, BezgelorWorld.Path.Missions.started?(progress))
        _ -> equal_only(comparison, not progress.completed)
      end
    else
      _ -> equal_only(comparison, false)
    end
  end

  # 31 ("Distance requirement not met"): a unit of Creature2 `objectId` within `value` metres (3D)
  # of the unit, Equal; NotEqual: none. Every unit counts, the dead too (`:creature_near`,
  # the zone's lookup).
  defp condition_met?({@type_creature_near, comparison, creature_id, range}, unit) do
    case {Map.get(unit, :creature_near), Map.get(unit, :position)} do
      {near, {_, _, _} = position} when is_function(near, 3) ->
        equal_only(comparison, near.(creature_id, position, range))

      _ ->
        :unhandled
    end
  end

  # 231 ("Eldan augmentation requirement not met"): the AMP (EldanAugmentation) `objectId` is
  # among the player's AMPs unlocked by item (Equal) or not (NotEqual). Only a player has the list
  # (ServerUnlockedAmps; an AMP with an unlock item cannot be slotted without it), so any other
  # unit fails. Its uses are the AMP unlock spells (NotEqual: unlock
  # once).
  defp condition_met?({@type_amp_unlocked, comparison, amp_id, _value}, %{type: :player} = unit),
    do: equal_only(comparison, amp_id in (Map.get(unit, :unlocked_amps) || []))

  defp condition_met?({@type_amp_unlocked, _comparison, _amp_id, _value}, _unit), do: false

  # 69 ("Challenge requirement not met"): Challenge `objectId` is active for the player (Equal) or
  # not (NotEqual). 74 ("The specified challenge is locked"): it is unlocked (Equal) or not. Both
  # read the state the player's challenge list sends (`:challenges`); without it they fail.
  defp condition_met?({type, comparison, challenge_id, _value}, %{challenges: %BezgelorWorld.Challenge{} = s})
       when type in [@type_challenge_active, @type_challenge_unlocked] do
    held? =
      if type == @type_challenge_active,
        do: BezgelorWorld.Challenge.active?(s, challenge_id),
        else: BezgelorWorld.Challenge.unlocked?(s, challenge_id)

    equal_only(comparison, held?)
  end

  defp condition_met?({type, _comparison, _challenge_id, _value}, _unit)
       when type in [@type_challenge_active, @type_challenge_unlocked],
       do: false

  # 245: the DyeColorRamp `objectId` is known by the player's account (a dye unlock for it) and its
  # own prerequisite (`prerequisiteId`) holds (Equal); NotEqual: not. Only a player has dyes; any
  # other unit fails. Its uses are the Learn Dye spells (NotEqual: learn once) and account items.
  defp condition_met?({@type_dye_known, comparison, ramp_id, _value}, %{type: :player, account_id: account} = unit)
       when is_integer(account) do
    known? =
      BezgelorWorld.Account.Unlocks.dye_ramp_known?(account, ramp_id) and
        case Store.get_dye_color_ramp(ramp_id) do
          {:ok, ramp} -> met?(Map.get(ramp, :prerequisiteId, 0), unit)
          _ -> false
        end

    equal_only(comparison, known?)
  end

  defp condition_met?({@type_dye_known, _comparison, _ramp_id, _value}, _unit), do: false

  # 275: the item (Item2) `objectId` is unlocked in the account's costume wardrobe (Equal) or not
  # (NotEqual). Only a player has a wardrobe; any other unit fails. Its uses are account items,
  # claimed once (with an ItemOnCharacter-like 246 NotEqual beside it).
  defp condition_met?({@type_costume_item, comparison, item_id, _value}, %{type: :player, account_id: account})
       when is_integer(account),
       do: equal_only(comparison, BezgelorDb.Costumes.unlocked?(account, item_id))

  defp condition_met?({@type_costume_item, _comparison, _item_id, _value}, _unit), do: false

  # 67 ("You do not meet the path mission requirement"): PathMission `value` is completed (Equal) or
  # not (NotEqual), in any episode; a mission the player does not have is not completed.
  defp condition_met?({@type_path_mission_done, comparison, _object_id, mission_id}, %{path_missions: missions}) do
    done? = match?(%{completed: true}, Map.get(missions, mission_id))
    equal_only(comparison, done?)
  end

  # 155 ("Path mission requirement not met"): the PathMissionState of PathMission `objectId`
  # (`Path.Missions.display_state/3`; 0 for a mission the player does not have) against `value`, any
  # comparison.
  defp condition_met?({@type_path_mission_state, comparison, mission_id, value}, %{path_missions: missions} = unit) do
    state =
      with %{} = progress <- Map.get(missions, mission_id),
           %{} = row <- BezgelorData.Paths.mission(mission_id) do
        BezgelorWorld.Path.Missions.display_state(progress, row, Map.get(unit, :path_ended_holdouts) || MapSet.new())
      else
        _ -> 0
      end

    compare_value(comparison, state, value)
  end

  # 123 ("Public event objective requirement not met"): the count of PublicEventObjective
  # `objectId` against `value`, any comparison, while its event is active; an objective of no
  # active event the player is in counts 0.
  defp condition_met?({@type_public_event_count, comparison, objective_id, value}, unit) do
    count = Map.get(Map.get(unit, :public_event_objective_counts) || %{}, objective_id, 0)
    compare_value(comparison, count, value)
  end

  # 71: the unit's Vital `objectId` as a percentage of its maximum against `value`, any comparison
  # (as a float); a unit with no maximum for it fails.
  defp condition_met?({@type_vital_percent, comparison, vital, value}, unit) do
    case Vital.percent(unit, vital) do
      nil -> false
      percent -> compare_value(comparison, percent, value)
    end
  end

  # 125 ("Challenge requirement not met"): Challenge `objectId` is on cooldown for the player (Equal)
  # or not (NotEqual), from the player's challenges (`:challenges`); without them it fails.
  defp condition_met?({@type_challenge_cooldown, comparison, challenge_id, _value}, %{challenges: %BezgelorWorld.Challenge{} = s}),
    do: equal_only(comparison, BezgelorWorld.Challenge.on_cooldown?(s, challenge_id, System.system_time(:millisecond)))

  defp condition_met?({@type_challenge_cooldown, _comparison, _challenge_id, _value}, _unit), do: false

  # 91 ("Incorrect path level"): the level of the player's active path against `value`, any
  # comparison; a unit without a path level fails.
  defp condition_met?({@type_path_level, comparison, _object_id, value}, %{path_level: level}) when is_integer(level),
    do: compare_value(comparison, level, value)

  defp condition_met?({@type_path_level, _comparison, _object_id, _value}, _unit), do: false

  # 51 ("You do not have the correct number of items"): how many of item `objectId` the unit
  # carries (equipped items and bags; the supply satchel is not counted here) against `value`, any
  # comparison.
  defp condition_met?({@type_item_count, comparison, item_id, value}, unit) do
    case item_count(unit, item_id) do
      nil -> :unhandled
      n -> compare_value(comparison, n, value)
    end
  end

  # 107 ("Quest object requirement not met"): the checklist bit of a non-player unit in PathMission
  # `objectId`'s objective flags (the player's mission). The unit checked is the unit, or, when it
  # is a player, the other unit of the check; with no non-player unit Equal fails and NotEqual holds.
  defp condition_met?({@type_path_checklist, comparison, mission_id, _value}, %{path_missions: missions} = unit) do
    subject =
      if Map.get(unit, :type) == :player,
        do: Map.get(unit, :prerequisite_other_unit),
        else: unit

    checked? =
      case {subject, Map.get(missions, mission_id)} do
        {%{type: type, checklist_index: bit}, %{} = progress} when type != :player and is_integer(bit) ->
          BezgelorWorld.Path.Missions.bit?(progress, bit)

        _ ->
          false
      end

    equal_only(comparison, checked?)
  end

  # 119 ("Public event objective object requirement not met"): the checklist bit of a non-player
  # unit (its QuestChecklistIdx) in PublicEventObjective `objectId`'s checklist mask, while its event
  # is active. The unit checked is the unit, or, when it is a player, the other unit of the check;
  # with no non-player unit Equal fails and NotEqual holds.
  defp condition_met?({@type_event_checklist, comparison, objective_id, _value}, unit) do
    subject =
      if Map.get(unit, :type) == :player,
        do: Map.get(unit, :prerequisite_other_unit),
        else: unit

    checked? =
      case {subject, Map.get(Map.get(unit, :public_event_checklists) || %{}, objective_id)} do
        {%{type: type, checklist_index: bit}, mask} when type != :player and is_integer(bit) and bit in 0..31 and is_integer(mask) ->
          Bitwise.band(mask, Bitwise.bsl(1, bit)) != 0

        _ ->
          false
      end

    equal_only(comparison, checked?)
  end

  # 201 ("Achievement object requirement not met"): bit `value` (0-63) of Achievement `objectId`'s
  # progress (its checklist: data0 the low 32 bits, data1 the high ones) is set (Equal) or not.
  defp condition_met?({@type_achievement_bit, comparison, achievement_id, bit}, unit) when bit in 0..63 do
    bits = Map.get(Map.get(unit, :achievement_bits) || %{}, achievement_id, 0)
    equal_only(comparison, Bitwise.band(bits, Bitwise.bsl(1, bit)) != 0)
  end

  defp condition_met?({@type_achievement_bit, comparison, _achievement_id, _bit}, _unit),
    do: equal_only(comparison, false)

  # 83 ("Vehicle conditions not met"): the unit rides a vehicle (`:vehicle`, `%{creature_id, seat}`)
  # of Creature2 `objectId` (0: any) in seat `value` (-1, 0xFFFFFFFF in the data: any); Equal, or
  # NotEqual for its negation. A unit in no vehicle: Equal fails, NotEqual holds.
  defp condition_met?({@type_vehicle, comparison, creature_id, seat}, unit) do
    riding? =
      case Map.get(unit, :vehicle) do
        %{creature_id: vehicle, seat: s} ->
          (creature_id == 0 or vehicle == creature_id) and (seat in [-1, 0xFFFFFFFF] or s == seat)

        _ ->
          false
      end

    equal_only(comparison, riding?)
  end

  # 196 ("Racial requirement not met"): the unit's UnitRace (its Creature2 `unitRaceId`; 0 for a
  # unit without one) Equal / NotEqual `value`.
  defp condition_met?({@type_unit_race, comparison, _object_id, value}, unit) do
    race =
      with id when is_integer(id) <- Map.get(unit, :creature_id),
           {:ok, row} <- Store.get_creature_full(id) do
        Map.get(row, :unitRaceId) || 0
      else
        _ -> 0
      end

    equal_only(comparison, race == value)
  end

  # 10 ("Gender requirement not met"): the player's sex (`:sex`; 3 when there is none) Equal /
  # NotEqual `value`.
  defp condition_met?({@type_gender, comparison, _object_id, value}, unit),
    do: equal_only(comparison, (Map.get(unit, :sex) || 3) == value)

  # 218 ("Datacube requirement not met"): the player knows Datacube `objectId` (`:datacubes`, those
  # it has and the entries of its volumes) (Equal) or not; a unit that is no player fails.
  defp condition_met?({@type_datacube, comparison, datacube_id, _value}, %{type: :player} = unit),
    do: equal_only(comparison, MapSet.member?(Map.get(unit, :datacubes) || MapSet.new(), datacube_id))

  defp condition_met?({@type_datacube, _comparison, _datacube_id, _value}, _unit), do: false

  # 95 ("Distance requirements not met"): the squared distance (3D, whole) between the unit and the
  # other unit of the check against `value` squared, any comparison. With no other unit: only
  # NotEqual holds.
  defp condition_met?({@type_other_distance, comparison, _object_id, value}, unit) do
    case {Map.get(unit, :position), get_in(unit, [Access.key(:prerequisite_other_unit, %{}), :position])} do
      {{x, y, z}, {ox, oy, oz}} ->
        squared = trunc((ox - x) * (ox - x) + (oy - y) * (oy - y) + (oz - z) * (oz - z))
        compare_value(comparison, squared, value * value)

      _ ->
        comparison == @not_equal
    end
  end

  # 110 ("Player path mission count not correct"): PathMission `objectId`'s objective count
  # (`Path.Missions.objective_count/2`; 0 for a mission the player does not have) against `value`,
  # any comparison.
  defp condition_met?({@type_path_mission_count, comparison, mission_id, value}, %{path_missions: missions}) do
    count =
      with %{} = progress <- Map.get(missions, mission_id),
           %{} = row <- BezgelorData.Paths.mission(mission_id) do
        BezgelorWorld.Path.Missions.objective_count(progress, row)
      else
        _ -> 0
      end

    compare_value(comparison, count, value)
  end

  # 233 ("Spell requirement not met"): the player knows the base ability of Spell4 `objectId` and its
  # tier in the active set is at least that spell's tier (Equal), or is below it (NotEqual). A unit
  # that is no player, or a spell it does not know, fails.
  defp condition_met?({@type_ability_tier, comparison, spell4_id, _value}, %{type: :player, ability_tiers: tier_of} = unit)
       when is_function(tier_of, 1) do
    with {:ok, spell} <- Store.get(:spells, spell4_id),
         base when is_integer(base) and base > 0 <- Map.get(spell, :base_spell_id),
         true <- base in (Map.get(unit, :abilities) || []) do
      below? = tier_of.(base) < (Map.get(spell, :tier_index) || 1)

      case comparison do
        @equal -> not below?
        @not_equal -> below?
        _ -> false
      end
    else
      _ -> false
    end
  end

  defp condition_met?({@type_ability_tier, _comparison, _spell4_id, _value}, _unit), do: false

  # 220: bit `value` of PathMission `objectId`'s objective flags (one entry of its checklist) is set
  # (Equal) or not (NotEqual); a mission the player does not have: only NotEqual holds.
  defp condition_met?({@type_path_mission_bit, comparison, mission_id, bit}, %{path_missions: missions}) do
    case Map.get(missions, mission_id) do
      %{} = progress when bit in 0..31 -> equal_only(comparison, BezgelorWorld.Path.Missions.bit?(progress, bit))
      _ -> comparison == @not_equal
    end
  end

  # 24 and 25 ("You cannot do that"): bit `value` of the phases the player sees (`:phases_visible`,
  # ServerPhaseVisibilityWorldLocation; phase 1 alone when none was set) is set (Equal) or not.
  defp condition_met?({type, comparison, _object_id, bit}, unit) when type in [@type_phase_seen, @type_phase_seen_too] do
    visible = Map.get(unit, :phases_visible) || 1
    equal_only(comparison, bit in 0..31 and Bitwise.band(visible, Bitwise.bsl(1, bit)) != 0)
  end

  # 149 ("State requirement not met"): 1 when the unit is in combat, else 0, Equal / NotEqual
  # `value` (the same state that switches the player's sprint between its in-combat and normal
  # spells).
  defp condition_met?({@type_combat_state, comparison, _object_id, value}, unit),
    do: equal_only(comparison, if(Map.get(unit, :in_combat?, false) == true, do: 1, else: 0) == value)

  # 87 ("Moving requirement not met"): the unit is moving (Equal) or not (NotEqual), from `:moving?`.
  defp condition_met?({@type_moving, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :moving?, false) == true)

  # 80 ("You do not meet the health requirements"): the unit's health (not a percentage) against
  # `value`, any comparison.
  defp condition_met?({@type_health_amount, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(unit, :health) || 0, value)

  # 114 ("Vital requirement not met"): the unit's Vital `objectId` against its Vital `value`, any
  # comparison (two of its own vitals compared).
  defp condition_met?({@type_vital_vs_vital, comparison, vital, other_vital}, unit),
    do: compare_value(comparison, Vital.value(unit, vital), Vital.value(unit, other_vital))

  # 131 ("Level requirement not met"): the unit's level against the other unit's level, any
  # comparison; with no other unit only NotEqual holds.
  defp condition_met?({@type_level_vs_other, comparison, _object_id, _value}, unit) do
    case {Map.get(unit, :level), get_in(unit, [Access.key(:prerequisite_other_unit, %{}), :level])} do
      {mine, theirs} when is_integer(mine) and is_integer(theirs) -> compare_value(comparison, mine, theirs)
      _ -> comparison == @not_equal
    end
  end

  # 13 ("Item equipment requirement not met"): item `value` is equipped (Equal) or not (NotEqual):
  # `:equipped_items`, else the character's equipped items.
  defp condition_met?({@type_item_equipped, comparison, _object_id, item_id}, unit) do
    equipped =
      case unit do
        %{equipped_items: ids} ->
          ids

        %{character_id: id} when is_integer(id) ->
          model = BezgelorWorld.Inventory.load(id)
          for {0, bag} <- model.bags, {_index, item} <- bag.items, do: item.item_id

        _ ->
          nil
      end

    case equipped do
      nil -> :unhandled
      ids -> equal_only(comparison, item_id in ids)
    end
  end

  # 8 ("Item proficiency requirement not met"): the player's item proficiencies (its class's
  # startingItemProficiencies) include ItemProficiency `value`'s bitMask; a value with no mask holds. Equal, or NotEqual for its negation.
  defp condition_met?({@type_item_proficiency, comparison, _object_id, proficiency}, unit) do
    mask =
      case Store.get_class(Map.get(unit, :class)) do
        {:ok, class} -> Map.get(class, :startingItemProficiencies) || 0
        _ -> 0
      end

    # ItemProficiency 1-22 have bitMask 1 << (id - 1); 23 has none, and a value with no mask holds.
    held? = proficiency not in 1..22 or Bitwise.band(mask, Bitwise.bsl(1, proficiency - 1)) != 0
    equal_only(comparison, held?)
  end

  # 141 ("You are out of bounds"): the unit is within WorldLocation2 `objectId`'s radius (3D, in the
  # location's world) (Equal) or not (NotEqual); an unknown location, or another world, fails.
  defp condition_met?({@type_in_location, comparison, location_id, _value}, unit) do
    with {:ok, wl} <- Store.get_world_location(location_id),
         world when is_integer(world) <- Map.get(unit, :world_id),
         true <- Map.get(wl, :worldId) == world,
         {x, y, z} <- Map.get(unit, :position) do
      d = :math.sqrt(:math.pow(x - wl.position0, 2) + :math.pow(y - wl.position1, 2) + :math.pow(z - wl.position2, 2))
      equal_only(comparison, d < (wl.radius || 0.0))
    else
      _ -> false
    end
  end

  # 53 ("You do not meet the player path episode requirement"): the player's current path episode
  # is `value` (Equal) or not (NotEqual).
  defp condition_met?({@type_path_episode, comparison, _object_id, episode}, unit),
    do: equal_only(comparison, Map.get(unit, :path_episode) == episode)

  # 215 ("Shield requirement not met"): the unit's shield as a percentage of its maximum against
  # `value`, any comparison (as a float); a unit with no maximum shield fails.
  defp condition_met?({@type_shield_percent, comparison, _object_id, value}, unit) do
    case Vital.percent(unit, 3) do
      nil -> false
      percent -> compare_value(comparison, percent, value)
    end
  end

  # 20 ("Incorrect party size"): the player's group size (0 when ungrouped) against `value`, any
  # comparison: `:party_size`, else the group of the unit's character.
  defp condition_met?({@type_party_size, comparison, _object_id, value}, unit) do
    size =
      case unit do
        %{party_size: n} -> n
        %{character_id: id} when is_integer(id) -> length(BezgelorWorld.Group.Manager.members(id))
        _ -> 0
      end

    compare_value(comparison, size, value)
  end

  # 84 ("Mount conditions not met"): the unit rides a mount (`:mount`, `%{creature_id, seat}`) of
  # Creature2 `objectId` (0: any) in seat `value` (-1, 0xFFFFFFFF in the data: any); Equal, or
  # NotEqual for its negation. A unit on no mount: Equal fails, NotEqual holds.
  defp condition_met?({@type_mounted, comparison, creature_id, seat}, unit) do
    riding? =
      case Map.get(unit, :mount) do
        %{creature_id: mount, seat: s} ->
          (creature_id == 0 or mount == creature_id) and (seat in [-1, 0xFFFFFFFF] or s == seat)

        _ ->
          false
      end

    equal_only(comparison, riding?)
  end

  # 70 ("Challenge tier requirement not met"): the current tier of Challenge `objectId` (`:challenges`)
  # is above `value` (Equal), or not (NotEqual); without the player's challenges Equal fails.
  defp condition_met?({@type_challenge_tier, comparison, challenge_id, tier}, %{challenges: %BezgelorWorld.Challenge{} = s}),
    do: equal_only(comparison, BezgelorWorld.Challenge.current_tier(s, challenge_id) > tier)

  defp condition_met?({@type_challenge_tier, comparison, _challenge_id, _tier}, _unit),
    do: equal_only(comparison, false)

  # 176 ("Challenge object requirement not met"): while Challenge `objectId` runs, the bit of a
  # non-player unit (its QuestChecklistIdx) in the challenge's objective completion as it is sent.
  # The unit checked is the unit, or, when it is a player, the other unit of the check; with no
  # non-player unit Equal fails and NotEqual holds.
  defp condition_met?({@type_challenge_checklist, comparison, challenge_id, _value}, unit) do
    subject =
      if Map.get(unit, :type) == :player,
        do: Map.get(unit, :prerequisite_other_unit),
        else: unit

    checked? =
      case {subject, Map.get(unit, :challenges)} do
        {%{type: type, checklist_index: bit}, %BezgelorWorld.Challenge{} = s}
        when type != :player and bit in 0..31 ->
          BezgelorWorld.Challenge.active?(s, challenge_id) and
            Bitwise.band(BezgelorWorld.Challenge.objective_completion_of(s, challenge_id), Bitwise.bsl(1, bit)) != 0

        _ ->
          false
      end

    equal_only(comparison, checked?)
  end

  # 240: the type of the world the unit is in (World.type) is `objectId` (Equal) or not (NotEqual); a
  # unit with no known world reads type 0.
  defp condition_met?({@type_world_type, comparison, world_type, _value}, unit) do
    type =
      with id when is_integer(id) <- Map.get(unit, :world_id),
           {:ok, world} <- Store.get_world(id) do
        Map.get(world, :type) || 0
      else
        _ -> 0
      end

    equal_only(comparison, type == world_type)
  end

  # 85 ("Taxi conditions not met"): the unit rides a taxi (`:taxi`, `%{creature_id}`) of Creature2
  # `objectId` (0: any) (Equal), or not (NotEqual).
  defp condition_met?({@type_on_taxi, comparison, creature_id, _value}, unit) do
    riding? =
      case Map.get(unit, :taxi) do
        %{creature_id: taxi} -> creature_id == 0 or taxi == creature_id
        _ -> false
      end

    equal_only(comparison, riding?)
  end

  # 77 any CC: one of the unit's 28 CC slots is held; object and value are not read.
  defp condition_met?({@type_any_cc, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Enum.any?(Map.get(unit, :cc_states) || [], &(&1 < 28)))

  # 18 world event: event `value` runs for the unit (the set ServerWorldEventState keeps).
  defp condition_met?({@type_world_event, comparison, _object_id, value}, unit),
    do: equal_only(comparison, MapSet.member?(Map.get(unit, :world_events) || MapSet.new(), value))

  # 41 zone exploration: the percent of zone map `objectId` the unit has revealed (exact, not
  # rounded) compared with `value`.
  defp condition_met?({@type_zone_explored, comparison, map_zone_id, value}, unit) do
    explored = BezgelorWorld.Lore.ZoneMap.explored(Map.get(unit, :zone_map) || %{}, map_zone_id)
    compare_value(comparison, explored, value)
  end

  # 148 settler infrastructure: the state (Inactive 0, Building 1, Built 2) of settler project
  # `objectId` (PathSettlerInfrastructure) is `value`; a project never started is Inactive.
  defp condition_met?({@type_settler_infrastructure, comparison, infrastructure_id, value}, unit) do
    state = Map.get(Map.get(unit, :settler_infrastructures) || %{}, infrastructure_id, 0)
    equal_only(comparison, state == value)
  end

  # 111 hazard: hazard `objectId` is in the unit's hazard list with its third flag set; `value`
  # is not read.
  defp condition_met?({@type_hazard, comparison, hazard_id, _value}, unit),
    do: equal_only(comparison, match?(%{shown: true}, Map.get(Map.get(unit, :hazards) || %{}, hazard_id)))

  # 232 plane: the unit sees a plane of mask `value` (planes visible & value != 0).
  defp condition_met?({@type_plane, comparison, _object_id, value}, unit),
    do: equal_only(comparison, Bitwise.band(Map.get(unit, :planes_visible) || 0, value) != 0)

  # 217 PvP flagged: the unit's "flagged for PvP" (bit 0 of its PvP flags, 1 or 0) compared with
  # `value`.
  defp condition_met?({@type_pvp_flagged, comparison, _object_id, value}, unit) do
    flagged = Bitwise.band(Map.get(unit, :pvp_flags) || 0, 1)
    if comparison in [@equal, @not_equal], do: compare_value(comparison, flagged, value), else: false
  end

  # 199 public event running: the public event `objectId` the unit is in is active (its status
  # Active, 1); `value` is not read.
  defp condition_met?({@type_public_event_running, comparison, event_id, _value}, unit),
    do: equal_only(comparison, Enum.member?(Map.get(unit, :public_events) || [], event_id))

  # 106 other unit in the group: the other unit of the check (a spell's target) is a member of
  # the unit's group; with no other unit, Equal fails and NotEqual holds. `value` is not read.
  defp condition_met?({@type_other_in_group, comparison, _object_id, _value}, unit) do
    member? =
      case {Map.get(unit, :character_id), Map.get(unit, :prerequisite_other_unit)} do
        {id, %{character_id: other}} when is_integer(id) and is_integer(other) ->
          other in BezgelorWorld.Group.Manager.members(id)

        _ ->
          false
      end

    equal_only(comparison, member?)
  end

  # 162 public event objective percent: how far objective `objectId` of an active event the unit
  # is in has gone (count over required, 0-100) compared with `value`; an objective the unit
  # doesn't know reads 0.
  defp condition_met?({@type_public_event_objective_percent, comparison, objective_id, value}, unit) do
    percent = Map.get(Map.get(unit, :public_event_objective_percents) || %{}, objective_id, 0.0)
    compare_value(comparison, percent, value)
  end

  # 200 public event checklist bits: the checklist mask of objective `objectId` (an active event the
  # unit is in) shares a bit with `value`; a `value` of 0 never does.
  defp condition_met?({@type_public_event_checklist_bits, comparison, objective_id, value}, unit) do
    mask = Map.get(Map.get(unit, :public_event_checklists) || %{}, objective_id, 0)
    equal_only(comparison, Bitwise.band(mask, value) != 0)
  end

  # 170 open interaction: the player has ClientSideInteraction `value` open (0: any one). The
  # player is the unit, or the other unit of a creature's check.
  defp condition_met?({@type_active_csi, comparison, _object_id, value}, unit) do
    csi = Map.get(unit, :active_csi) || get_in(unit, [Access.key(:prerequisite_other_unit, %{}), Access.key(:active_csi)])
    equal_only(comparison, is_integer(csi) and (value == 0 or csi == value))
  end

  # 136 item quality: the item's quality (ItemQuality) compared with `objectId`.
  defp condition_met?({@type_item_quality, comparison, quality, _value}, %{item: item}),
    do: compare_value(comparison, Map.get(item, :quality_id) || 0, quality)

  # 90 on a platform: the unit stands on a moving platform (the unit its movement is relative to);
  # `objectId` and `value` are not read.
  defp condition_met?({@type_on_platform, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :platform) != nil)

  # 135 item type: the item's Item2Type is `objectId` (Equal) or isn't (NotEqual).
  defp condition_met?({@type_item_type, comparison, type_id, _value}, %{item: item}),
    do: equal_only(comparison, (Map.get(item, :type_id) || 0) == type_id)

  # 146 item tradeskill tier: the item's tier in the tradeskill of TradeskillTier `objectId` (the
  # highest tier whose itemLevelMin is at most the item's level, at least 1) compared with that
  # row's tier; `value` is not read. The item's level is its required level (1 when 0) unless
  # its flags have bit 0, then its power level.
  defp condition_met?({@type_item_tradeskill_tier, comparison, tier_id, _value}, %{item: item}) do
    case BezgelorData.Tradeskills.tier_row(tier_id) do
      %{tradeSkillId: skill, tier: wanted} ->
        level = item_tradeskill_level(item)

        tier =
          BezgelorData.Store.list(:tradeskill_tiers)
          |> Enum.filter(&(&1.tradeSkillId == skill and &1.itemLevelMin <= level))
          |> Enum.map(& &1.tier)
          |> Enum.max(fn -> 1 end)

        compare_value(comparison, max(tier, 1), wanted)

      _ ->
        false
    end
  end

  # 9 episode: the state of quest Episode `objectId` for the unit (Unknown 0, Mentioned 1,
  # Active 2, Complete 3; BezgelorWorld.Quest.Episodes) is `value`.
  defp condition_met?({@type_episode, comparison, episode_id, value}, unit),
    do: equal_only(comparison, BezgelorWorld.Quest.Episodes.state(Map.get(unit, :quests), episode_id) == value)

  # 160 challenge count: the current count of Challenge `objectId` (0 when it isn't running) compared
  # with `value`; the player's challenges, or the player's when a creature is checked for it.
  defp condition_met?({@type_challenge_count, comparison, challenge_id, value}, unit) do
    count =
      case Map.get(unit, :challenges) || get_in(unit, [Access.key(:prerequisite_other_unit, %{}), Access.key(:challenges)]) do
        %BezgelorWorld.Challenge{} = s -> BezgelorWorld.Challenge.current_count(s, challenge_id)
        _ -> 0
      end

    compare_value(comparison, count, value)
  end

  # 61 path missions done: how many missions of PathEpisode `objectId` (0: the unit's current one)
  # the unit has completed, leaving out missions with pathMissionFlags 0x40, compared with `value`.
  defp condition_met?({@type_path_missions_done, comparison, episode_id, value}, %{path_missions: missions} = unit) do
    episode = if episode_id == 0, do: Map.get(unit, :path_episode), else: episode_id

    count = Enum.count(missions, fn {id, mission} -> match?(%{completed: true}, mission) and counted_mission?(id, episode) end)
    compare_value(comparison, count, value)
  end

  defp condition_met?({@type_path_missions_done, comparison, _episode_id, value}, _unit),
    do: compare_value(comparison, 0, value)

  # 113 hazard meter: the meter of hazard `objectId` in the unit's hazard list (-1.0 when the
  # hazard isn't there) compared with `value`.
  defp condition_met?({@type_hazard_meter, comparison, hazard_id, value}, unit) do
    meter =
      case Map.get(Map.get(unit, :hazards) || %{}, hazard_id) do
        %{meter: m} -> m
        _ -> -1.0
      end

    compare_value(comparison, meter, value)
  end

  # 112 hazard band: the unit's meter of hazard `objectId` is in band `value` (0..4). Bands 0..3 are
  # cut by the Hazard row's meterThreshold00..02 (percent of the max; a 0 threshold ends the list,
  # past the last one is band 3 or 4); band 4 is also a full meter. No such hazard: only "not" holds.
  defp condition_met?({@type_hazard_band, comparison, hazard_id, band}, unit) do
    held? =
      with %{meter: meter} = entry <- Map.get(Map.get(unit, :hazards) || %{}, hazard_id),
           {:ok, row} <- BezgelorData.Store.get_hazard(hazard_id),
           max when is_number(max) and max > 0 <- Map.get(entry, :max) || Map.get(row, :meterMaxValue) do
        hazard_band?(meter, max, row, band)
      else
        _ -> false
      end

    equal_only(comparison, held?)
  end

  # 115 unit property: the unit's UnitProperty2 `objectId` (its UnitProperty2 default when the unit
  # doesn't carry it; nothing past property 196) compared with `value`.
  defp condition_met?({@type_unit_property, comparison, property, value}, unit) when property <= 196 do
    actual = Map.get(Map.get(unit, :properties) || %{}, property) || BezgelorData.Store.unit_property_default(property)
    compare_value(comparison, actual, value)
  end

  defp condition_met?({@type_unit_property, comparison, _property, value}, _unit),
    do: compare_value(comparison, 0.0, value)

  # 29 time of day: the game hour (BezgelorWorld.GameTime, or `:game_hour` when the unit carries
  # one) compared with `value`.
  defp condition_met?({@type_time_of_day, comparison, _object_id, value}, unit) do
    hour = Map.get(unit, :game_hour) || BezgelorWorld.GameTime.hour()
    compare_value(comparison, hour, value)
  end

  # 167 live event: LiveEvent `objectId` is running (Equal) or not (NotEqual): the unit's
  # `:live_events` when it carries them, else the festivals running today. `value` is not read.
  defp condition_met?({@type_live_event, comparison, live_event_id, _value}, unit) do
    running = Map.get(unit, :live_events) || BezgelorWorld.LiveEvents.active_ids()
    equal_only(comparison, MapSet.member?(running, live_event_id))
  end

  # 273 entitlement count: a player's count of Entitlement `objectId` (account and character
  # together; 0 when it has none) compared with `value`. Not a player: nothing holds.
  defp condition_met?({@type_entitlement_count, comparison, entitlement_id, value}, %{entitlements: counts}),
    do: compare_value(comparison, Map.get(counts, entitlement_id, 0), value)

  defp condition_met?({@type_entitlement_count, _comparison, _entitlement_id, _value}, _unit), do: false

  # 226 entitlement held: the player's account has entitlement `objectId` (any count), Equal; or has not,
  # NotEqual. Another kind of unit: nothing holds. Gates units only some accounts see (Creature2 visibility).
  defp condition_met?({@type_entitlement_held, comparison, entitlement_id, _value}, %{entitlements: counts} = unit)
       when not is_map_key(unit, :type) or :erlang.map_get(:type, unit) == :player,
       do: equal_only(comparison, Map.get(counts, entitlement_id, 0) > 0)

  defp condition_met?({@type_entitlement_held, _comparison, _entitlement_id, _value}, _unit), do: false

  # 124 challenge completions: how many times the player completed challenge `objectId` compared with `value`
  # ("Invalid challenge completion count"), from the player's challenges (`:challenges`); without them it fails.
  defp condition_met?({@type_challenge_completions, comparison, challenge_id, value}, %{challenges: %BezgelorWorld.Challenge{} = s}),
    do: compare_value(comparison, BezgelorWorld.Challenge.completion_count(s, challenge_id), value)

  defp condition_met?({@type_challenge_completions, _comparison, _challenge_id, _value}, _unit), do: false

  # 93 spell type active: a spell acting on the unit (`:auras`) is of Spell4SpellTypes `objectId` (its
  # Spell4Base's spell4SpellTypesIdSpellType: 36 Adventure, 38 Path - Explorer), Equal; `value` isn't read.
  defp condition_met?({@type_spell_type_active, comparison, spell_type, _value}, unit) do
    active? =
      Enum.any?(Map.get(unit, :auras) || [], fn spell4_id ->
        with {:ok, %{base_spell_id: base}} <- Store.get(:spells, spell4_id),
             {:ok, row} <- Store.get_spell4_base(base),
             do: Map.get(row, :spell4SpellTypesIdSpellType) == spell_type,
             else: (_ -> false)
      end)

    equal_only(comparison, active?)
  end

  # 188 war party permission: the player's rank in its war party (guild type 3) has permission bit
  # `value`. Without a war party nothing holds.
  defp condition_met?({@type_warparty_permission, comparison, _object_id, bit}, %{character_id: cid})
       when is_integer(cid) and bit in 0..31 do
    held? =
      with %{permissions: %{^cid => mask}} <- BezgelorWorld.Guild.Manager.guild_of_type(cid, 3) do
        Bitwise.band(mask, Bitwise.bsl(1, bit)) != 0
      else
        _ -> false
      end

    equal_only(comparison, held?)
  end

  defp condition_met?({@type_warparty_permission, comparison, _object_id, _bit}, _unit),
    do: equal_only(comparison, false)

  # 185 guild perk: the player's guild (type 1) has unlocked perk `value` (0..127). Without a guild
  # only the "not" comparison holds.
  defp condition_met?({@type_guild_perk, comparison, _object_id, perk}, unit) do
    held? =
      with cid when is_integer(cid) <- Map.get(unit, :character_id),
           %{perks: perks} <- BezgelorWorld.Guild.Manager.guild_of_type(cid, 1) do
        perk in 0..127 and perk in perks
      else
        _ -> false
      end

    equal_only(comparison, held?)
  end

  # 171 scavenger hunt unit: the other unit is one of the clue units of the player's started
  # Explorer scavenger hunts (the ServerPathExplorerScavengerHuntClueAddUnitList lists, until the clue
  # is removed). Its Creature2 rows (all hunt targets) use it for their highlighted anim state.
  defp condition_met?({@type_scavenger_hunt_unit, comparison, _object_id, _value}, unit) do
    held? = MapSet.member?(Map.get(unit, :hunt_units) || MapSet.new(), Map.get(unit, :prerequisite_other))
    equal_only(comparison, held?)
  end

  # 241 has a residence: the player owns a house (the housing portal's Report Home, the house account
  # items). Only a player holds either comparison.
  defp condition_met?({@type_has_residence, comparison, _object_id, _value}, %{character_id: cid}) when is_integer(cid),
    do: equal_only(comparison, BezgelorWorld.Housing.residence_of(cid) != nil)

  defp condition_met?({@type_has_residence, _comparison, _object_id, _value}, _unit), do: false

  # 62 can scan: the other unit is scannable and none of the scan reward bits `value` were given for it
  # yet (its ServerPathScientistUnitScanParameters). Without the other unit only "not" holds.
  defp condition_met?({@type_can_scan, comparison, _object_id, bits}, unit) do
    held? =
      case Map.get(unit, :prerequisite_other_unit) do
        %{scannable: true} = other -> Bitwise.band(Map.get(other, :scan_reward_flags) || 0, bits) == 0
        _ -> false
      end

    equal_only(comparison, held?)
  end

  # 204 dueling: the player is in an active duel (blows land). Not a player: nothing holds.
  defp condition_met?({@type_dueling, comparison, _object_id, _value}, %{character_id: cid} = unit) when is_integer(cid),
    do: equal_only(comparison, Map.get(unit, :dueling?, false))

  defp condition_met?({@type_dueling, _comparison, _object_id, _value}, _unit), do: false

  # 266 is pet: the unit is a pet (entity type 24 or 25).
  defp condition_met?({@type_is_pet, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :entity_type) in [24, 25])

  # 187 warplot plug tier: the unit is a warplot plug (entity type 17) whose upgrade tier compares with
  # `value`. Any other unit: nothing holds.
  defp condition_met?({@type_warplot_plug_tier, comparison, _object_id, value}, %{entity_type: 17} = unit),
    do: compare_value(comparison, Map.get(unit, :plug_tier) || 0, value)

  defp condition_met?({@type_warplot_plug_tier, _comparison, _object_id, _value}, _unit), do: false

  # 194 ground mount / 195 hoverboard allowed here: no zone the player is in (its WorldZone and the
  # parents) has flag 0x10 (no mounts). The game also refuses where the player's model reports a
  # restricting place (deduced: indoors) unless a zone of the chain has flag 0x100 (6 zones); the
  # server can't see that place, so only the zone flags count here. Not a player: only "not" holds.
  defp condition_met?({type, comparison, _object_id, _value}, %{character_id: cid} = unit)
       when type in [@type_ground_mount_allowed, @type_hoverboard_allowed] and is_integer(cid) do
    zones = zone_and_parents(Map.get(unit, :world_zone_id) || 0, 0)

    blocked? =
      Enum.any?(zones, fn id ->
        match?({:ok, %{flags: f}} when is_integer(f) and Bitwise.band(f, 0x10) != 0, Store.get(:zones, id))
      end)

    equal_only(comparison, not blocked?)
  end

  defp condition_met?({type, comparison, _object_id, _value}, _unit)
       when type in [@type_ground_mount_allowed, @type_hoverboard_allowed],
       do: equal_only(comparison, false)

  # 268 account mode: the game's launch mode ("amode", 0..2) equals `objectId`. Mode 1 hides the CREDD
  # exchange managers and shows the Protostar Store Consultant. The server's mode is
  # `config :bezgelor_world, :account_mode` (0 by default; designed).
  defp condition_met?({@type_account_mode, comparison, mode, _value}, _unit),
    do: equal_only(comparison, Application.get_env(:bezgelor_world, :account_mode, 0) == mode)

  # 289 test realm: the realm's data center is a test one (its flag bit 0: the PTR). The server says so
  # with `config :bezgelor_world, :test_realm` (false by default; designed).
  defp condition_met?({@type_test_realm, comparison, _object_id, _value}, _unit),
    do: equal_only(comparison, Application.get_env(:bezgelor_world, :test_realm, false) == true)

  # 219 volume: a volume count kept only on the two developer test maps (worlds 166 "jackworld" and 167
  # "jack"). Anywhere else the check is false, so only "not" holds.
  defp condition_met?({@type_test_map_volume, comparison, _object_id, _value}, _unit),
    do: equal_only(comparison, false)

  # 104 effect group: one of the unit's auras has an effect whose Spell4EffectGroupList shares a group with
  # Spell4EffectGroupList `objectId`.
  defp condition_met?({@type_effect_group, comparison, list_id, _value}, unit) do
    wanted = MapSet.new(Store.spell4_effect_groups(list_id))

    held? =
      Enum.any?(Map.get(unit, :auras) || [], fn spell4_id ->
        Enum.any?(Store.get_spell4_effects(spell4_id), fn effect ->
          effect |> Map.get(:spell4EffectGroupListId, 0) |> Store.spell4_effect_groups() |> Enum.any?(&MapSet.member?(wanted, &1))
        end)
      end)

    equal_only(comparison, held?)
  end

  # 82 entity type: the unit's entity type equals `value`.
  defp condition_met?({@type_entity_type, comparison, _object_id, value}, unit),
    do: equal_only(comparison, Map.get(unit, :entity_type) == value)

  # 145 self-crafted weapon: the game holds Equal without reading anything (NotEqual never holds).
  defp condition_met?({@type_self_crafted_weapon, comparison, _object_id, _value}, _unit), do: comparison == @equal

  # 295: the game holds only NotEqual (with a unit); Equal never holds.
  defp condition_met?({@type_not_only, comparison, _object_id, _value}, _unit), do: comparison == @not_equal

  # 183 in a guild: the player belongs to any guild group (a guild, circle, war party...). Not a
  # player: only "not" holds.
  defp condition_met?({@type_in_guild, comparison, _object_id, _value}, unit) do
    member? =
      case Map.get(unit, :character_id) do
        cid when is_integer(cid) -> BezgelorWorld.Guild.Manager.guild_ids(cid) != []
        _ -> false
      end

    equal_only(comparison, member?)
  end

  # 279 aura on both: the unit and the other unit both carry an aura of Spell4 `value` (an AoE's target
  # check). Without the other unit nothing holds.
  defp condition_met?({@type_aura_both, comparison, _object_id, spell4_id}, unit) do
    case Map.get(unit, :prerequisite_other_unit) do
      %{} = other ->
        equal_only(comparison, spell4_id in (Map.get(unit, :auras) || []) and spell4_id in (Map.get(other, :auras) || []))

      _ ->
        false
    end
  end

  # 88 pet of: the unit is one of the other unit's pets. Without the other unit only "not" holds.
  defp condition_met?({@type_pet_of, comparison, _object_id, _value}, unit) do
    owner = Map.get(unit, :owner_guid)
    equal_only(comparison, owner != nil and owner == Map.get(unit, :prerequisite_other))
  end

  # 281 falling: the unit is falling (its movement state's falling flag).
  defp condition_met?({@type_falling, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :falling?, false) == true)

  # 225 level grants AMP points: the level is at least the first that grants them (GameFormula 942
  # dataint0, 10; 6 without the row). Read with the unit's level.
  defp condition_met?({@type_level_amp_points, comparison, _object_id, _value}, unit) do
    first =
      case Store.get_game_formula(942) do
        {:ok, %{dataint0: n}} when is_integer(n) -> n
        _ -> 6
      end

    equal_only(comparison, first <= (Map.get(unit, :level) || 1))
  end

  # 224 level grants ability tier points: the unit's level row (XpPerLevel) has abilityPointsPerLevel.
  # No row: nothing holds.
  defp condition_met?({@type_level_tier_points, comparison, _object_id, _value}, unit) do
    case Store.get_xp_per_level(Map.get(unit, :level) || 1) do
      {:ok, row} -> equal_only(comparison, (Map.get(row, :abilityPointsPerLevel) || 0) != 0)
      _ -> false
    end
  end

  # 237 bonus AMP points: the AMP points the player's Primal Matrix grants compared with `value`.
  # Not a player: nothing holds.
  defp condition_met?({@type_bonus_amp_points, comparison, _object_id, value}, %{character_id: cid} = unit) when is_integer(cid),
    do: compare_value(comparison, BezgelorWorld.PrimalMatrix.amp_points(Map.get(unit, :primal_matrix) || %{}, Map.get(unit, :class)), value)

  defp condition_met?({@type_bonus_amp_points, _comparison, _object_id, _value}, _unit), do: false

  # 235 bonus ability tier points: the tier points the player's Primal Matrix grants compared with
  # `value`. Not a player: nothing holds.
  defp condition_met?({@type_bonus_tier_points, comparison, _object_id, value}, %{character_id: cid} = unit) when is_integer(cid),
    do: compare_value(comparison, BezgelorWorld.PrimalMatrix.ability_points(Map.get(unit, :primal_matrix) || %{}, Map.get(unit, :class)), value)

  defp condition_met?({@type_bonus_tier_points, _comparison, _object_id, _value}, _unit), do: false

  # 150 economy / 151 quality of life / 152 security: the hub's avenue progress, in percent of the
  # PathSettlerHub `objectId` maximum (maxAvenueEconomy / QualityOfLife / Security), compared with
  # `value`. Progress comes from `:settler_hubs` (hub id => %{economy, quality_of_life, security}); none
  # known counts 0.
  defp condition_met?({type, comparison, hub_id, value}, unit) when type in [@type_hub_economy, @type_hub_quality_of_life, @type_hub_security] do
    {field, max_key} =
      case type do
        @type_hub_economy -> {:economy, :maxAvenueEconomy}
        @type_hub_quality_of_life -> {:quality_of_life, :maxAvenueQualityOfLife}
        @type_hub_security -> {:security, :maxAvenueSecurity}
      end

    case BezgelorData.Paths.row(:settler_hub, hub_id) do
      %{^max_key => max} when is_integer(max) and max > 0 ->
        current = get_in(unit, [Access.key(:settler_hubs, %{}), Access.key(hub_id, %{}), Access.key(field, 0)]) || 0
        compare_value(comparison, current / max * 100.0, value)

      _ ->
        false
    end
  end

  # 182 housing ownership: the player owns the residence of the other unit (a house or plug of a
  # residence). Not a player, or no residence: nothing holds.
  defp condition_met?({@type_residence_owner, comparison, _object_id, _value}, unit) do
    case other_residence(unit) do
      {%{owner_id: owner}, cid} -> equal_only(comparison, owner == cid)
      _ -> false
    end
  end

  # 186 residence neighbour: the player has a neighbour entry (neighbour or roommate) on the residence of
  # the other unit. Not a player, or no residence: nothing holds.
  defp condition_met?({@type_residence_neighbour, comparison, _object_id, _value}, unit) do
    case other_residence(unit) do
      {%{id: rid}, cid} -> equal_only(comparison, BezgelorDb.Housing.neighbour(rid, cid) != nil)
      _ -> false
    end
  end

  # 260 residence plug use: the player owns the residence of the other unit. (The game also lets others
  # use some plugs, by the plug's flags and the house's privacy; not followed here.) Not a player, or no
  # residence: nothing holds.
  defp condition_met?({@type_residence_plug_use, comparison, _object_id, _value}, unit) do
    case other_residence(unit) do
      {%{owner_id: owner}, cid} -> equal_only(comparison, owner == cid)
      _ -> false
    end
  end

  # 291 prime level: the highest prime level the player may pick in world `objectId` (its unlocked one
  # from `:prime_levels`, 1 by default, capped by World.primeLevelMax) compared with `value`. Only the
  # player itself holds it.
  defp condition_met?({@type_world_prime_level, comparison, world_id, value}, %{character_id: cid} = unit) when is_integer(cid) do
    unlocked = Map.get(Map.get(unit, :prime_levels) || %{}, world_id, 1)
    compare_value(comparison, min(unlocked, BezgelorWorld.Instances.Rules.max_prime_level(world_id)), value)
  end

  defp condition_met?({@type_world_prime_level, _comparison, _world_id, _value}, _unit), do: false

  # 244 has a bind point: the player has bound a Transmat (its BindPoint exists). Not a player: nothing
  # holds.
  defp condition_met?({@type_has_bind_point, comparison, _object_id, _value}, %{character_id: cid} = unit) when is_integer(cid),
    do: equal_only(comparison, (Map.get(unit, :bind_point_id) || 0) > 0)

  defp condition_met?({@type_has_bind_point, _comparison, _object_id, _value}, _unit), do: false

  # 269 countdown state: the player's countdown state (0, 1 or 2: GameFormula 1208's 60, 30 and 15
  # minute cycles) compared with `objectId`; the teleports (recall, house, capitals, Rapid Transport)
  # need it not to be 2. From `:countdown_state` (0 when unknown). Not a player: nothing holds.
  defp condition_met?({@type_countdown_state, comparison, state, _value}, %{character_id: cid} = unit) when is_integer(cid),
    do: compare_value(comparison, Map.get(unit, :countdown_state) || 0, state)

  defp condition_met?({@type_countdown_state, _comparison, _state, _value}, _unit), do: false

  # 139 item microchip: the item's microchip flags have the bit of `value` (7-13 give bits 0-6,
  # any other value no bit, so Equal fails and NotEqual holds); `objectId` is not read.
  defp condition_met?({@type_item_microchip, comparison, _object_id, value}, %{item: item}) do
    bit = if value in 7..13, do: Bitwise.bsl(1, value - 7), else: 0
    equal_only(comparison, Bitwise.band(Map.get(item, :microchip_flags) || 0, bit) != 0)
  end

  # 175 tradeskill talent: TradeskillBonus `objectId` is among the talents picked in one of the
  # player's active tradeskills; `value` is not read.
  defp condition_met?({@type_tradeskill_talent, comparison, bonus_id, _value}, unit) do
    picked? =
      with cid when is_integer(cid) <- Map.get(unit, :character_id) do
        cid
        |> BezgelorDb.Tradeskills.list_tradeskills()
        |> Enum.any?(&(&1.active and bonus_id in (&1.talents || [])))
      else
        _ -> false
      end

    equal_only(comparison, picked?)
  rescue
    _ -> equal_only(comparison, false)
  end

  # 42 group leader: the player leads its group; a player with no group counts as its own leader.
  # `objectId` and `value` are not read.
  defp condition_met?({@type_group_leader, comparison, _object_id, _value}, unit) do
    leader? =
      case Map.get(unit, :character_id) do
        cid when is_integer(cid) ->
          case BezgelorWorld.Group.Manager.group_id(cid) do
            nil -> true
            gid -> match?(%{leader: ^cid}, BezgelorWorld.Group.Manager.loot_settings(gid))
          end

        _ ->
          false
      end

    equal_only(comparison, leader?)
  end

  # 178 item in slot: the player has an item equipped in the slot of ItemSlot `objectId` (the
  # lowest bit of its equippedSlotFlags; a row with none, or past slot 30, fails Equal and NotEqual
  # alike). `value` is not read.
  defp condition_met?({@type_item_in_slot, comparison, slot_id, _value}, unit) do
    with {:ok, %{equippedSlotFlags: flags}} when is_integer(flags) and flags > 0 <-
           BezgelorData.Store.get(:item_slots, slot_id),
         index when index < 31 <- trunc(:math.log2(Bitwise.band(flags, -flags))),
         cid when is_integer(cid) <- Map.get(unit, :character_id) do
      model = BezgelorWorld.Inventory.load(cid)
      equipped? = Enum.any?(model.bags, fn {bag_id, bag} -> bag_id == 0 and Map.has_key?(bag.items, index) end)
      equal_only(comparison, equipped?)
    else
      _ -> false
    end
  end

  # 159 positional from the other unit: PositionalRequirement `objectId` with the two units swapped
  # from 108 (the unit within the cone round the other unit). With no other unit or no row, Equal
  # fails and NotEqual holds. `value` is not read.
  defp condition_met?({@type_positional_other, comparison, object_id, _value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit)
    inside? = is_map(other) and positioned?(other, unit, object_id) == true
    equal_only(comparison, inside?)
  end

  # Spell4Prerequisites (id => flags), the rows prerequisite 92 names.
  @spell4_prerequisite_flags %{1 => 0, 2 => 32, 3 => 96, 4 => 1024, 5 => 64, 6 => 96, 9 => 2048, 10 => 256, 11 => 352, 12 => 1, 13 => 8}

  # 92 recent event: an event the Spell4Prerequisites row `objectId` lists (flags 0x20, 0x40, 0x80,
  # 0x100, 0xc00) happened to the player within `value` ms. Only 0x100, a hit of the player's
  # landing, is kept (`:hit_landed_at`); it is the one the prerequisite rows use.
  defp condition_met?({@type_recent_event, comparison, row_id, value}, unit) do
    flags = Map.get(@spell4_prerequisite_flags, row_id, 0)

    at = Map.get(unit, :hit_landed_at)

    recent? =
      Bitwise.band(flags, 0x100) != 0 and is_integer(at) and
        System.monotonic_time(:millisecond) - at <= value

    equal_only(comparison, recent?)
  end

  # 55 resource value: the same check as 64, the unit's resource slot `objectId` against `value`;
  # a slot past 10 reads 0.
  defp condition_met?({@type_resource_value, comparison, slot, value}, unit) do
    actual = if slot in 0..10, do: Vital.value(unit, 5 + slot) || 0, else: 0
    compare_value(comparison, actual, value)
  end

  # 223 achievement object: the checklist bit of a non-player unit (its QuestChecklistIdx, 0-63)
  # is set in the progress of Achievement `objectId`. The unit checked is the unit, or, when it is
  # a player, the other unit; with no non-player unit Equal fails and NotEqual holds. The bits are
  # the viewing player's (`:achievement_bits` of the unit or of the other unit).
  defp condition_met?({@type_achievement_object, comparison, achievement_id, _value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit) || %{}
    subject = if Map.get(unit, :type) == :player, do: other, else: unit
    bits_of = fn u -> Map.get(Map.get(u, :achievement_bits) || %{}, achievement_id) end
    bits = bits_of.(unit) || bits_of.(other) || 0

    checked? =
      case subject do
        %{type: type, checklist_index: bit} when type != :player and is_integer(bit) and bit in 0..63 ->
          Bitwise.band(bits, Bitwise.bsl(1, bit)) != 0

        _ ->
          false
      end

    equal_only(comparison, checked?)
  end

  # 248 event virtual items: how many of virtual item `objectId` the player holds for the
  # VirtualItemDeposit objectives (type 28) of the running public events (`:event_virtual_items`,
  # `%{virtual_item_id => count}`, 0 without it), compared with `value`. Only a player is checked.
  defp condition_met?({@type_event_virtual_items, comparison, item_id, value}, unit) do
    case unit do
      %{type: :player} ->
        compare_value(comparison, Map.get(Map.get(unit, :event_virtual_items) || %{}, item_id, 0), value)

      _ ->
        false
    end
  end

  # 122 objective spawn: PublicEventObjective `objectId` is active (status 1) and the unit is one
  # of the units spawned for it (`:event_objective_spawns`, the objective ids it was spawned for).
  # The statuses are the unit's or the other unit's (the viewing player's). `value` is not read.
  defp condition_met?({@type_event_objective_spawn, comparison, objective_id, _value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit) || %{}

    status =
      Map.get(Map.get(unit, :public_event_objectives) || %{}, objective_id) ||
        Map.get(Map.get(other, :public_event_objectives) || %{}, objective_id)

    spawned? = objective_id in (Map.get(unit, :event_objective_spawns) || [])
    equal_only(comparison, status == 1 and spawned?)
  end

  # 267 raid: the player's group is a raid (GroupFlags 0x2); no group fails Equal. `objectId` and
  # `value` are not read.
  defp condition_met?({@type_group_raid, comparison, _object_id, _value}, unit) do
    raid? =
      with cid when is_integer(cid) <- Map.get(unit, :character_id),
           gid when gid != nil <- BezgelorWorld.Group.Manager.group_id(cid),
           %{flags: flags} when is_integer(flags) <- BezgelorWorld.Group.Manager.loot_settings(gid) do
        Bitwise.band(flags, 0x2) != 0
      else
        _ -> false
      end

    equal_only(comparison, raid?)
  end

  # 228 tradeskill known: the player has tradeskill `objectId`, active or not. `value` is not read.
  defp condition_met?({@type_tradeskill_known, comparison, tradeskill_id, _value}, unit) do
    known? =
      with cid when is_integer(cid) <- Map.get(unit, :character_id) do
        cid |> BezgelorDb.Tradeskills.list_tradeskills() |> Enum.any?(&(&1.tradeskill_id == tradeskill_id))
      else
        _ -> false
      end

    equal_only(comparison, known?)
  rescue
    _ -> equal_only(comparison, false)
  end

  # 21 schematic level: the check has no rule, so it never holds, whatever the comparison.
  defp condition_met?({@type_schematic_level, _comparison, _object_id, _value}, _unit), do: false

  # 234 warplot upgrade: the unit has enough of the warplot resource to pay the other unit's next
  # plug upgrade. The other unit (a warplot plug) carries `:warplot_upgrade_cost`, its
  # HousingWarplotPlugInfo upgradeCost01 at tier 0, upgradeCost02 at tier 1 (none past it). The
  # resource is vital 24, 23 or 22 as GameFormula 867 dataint0 is 2, 1 or else.
  defp condition_met?({@type_warplot_upgrade, comparison, _object_id, _value}, unit) do
    vital =
      case Store.get_game_formula(867) do
        {:ok, %{dataint0: 2}} -> 24
        {:ok, %{dataint0: 1}} -> 23
        _ -> 22
      end

    case get_in(unit, [Access.key(:prerequisite_other_unit, %{}), Access.key(:warplot_upgrade_cost)]) do
      cost when is_integer(cost) -> equal_only(comparison, (Vital.value(unit, vital) || 0) >= cost)
      _ -> false
    end
  end

  # 286 login days: the account's total daily login days (ServerDailyLoginUpdate's first field)
  # compared with `value`; players only. Six housing decor unlocks ask for 340 days.
  defp condition_met?({@type_login_days, comparison, _object_id, value}, %{type: :player} = unit) do
    days =
      case Map.get(unit, :login_days_total) do
        n when is_integer(n) ->
          n

        _ ->
          with account when is_integer(account) <- Map.get(unit, :account_id),
               %{total_days: n} <- BezgelorDb.DailyLogins.get(account),
               do: n,
               else: (_ -> 0)
      end

    compare_value(comparison, days, value)
  rescue
    _ -> compare_value(comparison, 0, value)
  end

  defp condition_met?({@type_login_days, _comparison, _object_id, _value}, _unit), do: false

  # 216 shield: the unit's current shield points against `value`, any comparison; a unit with no
  # shield has 0. Shield Burst pairs it with 215 ("below 25 % or empty"): 215 fails with no
  # maximum shield, this one doesn't.
  defp condition_met?({@type_shield_value, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(unit, :shield) || 0, value)

  # 277 both under spell: type 47 holds for the unit and for the other unit (an AoE's target check).
  defp condition_met?({@type_under_spell_both, comparison, object_id, value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit)

    other != nil and
      condition_met?({@type_under_spell_hidden, comparison, object_id, value}, unit) == true and
      condition_met?({@type_under_spell_hidden, comparison, object_id, value}, other) == true
  end

  # 278 both hidden stacks: type 76 holds for the unit and for the other unit (an AoE's target check).
  defp condition_met?({@type_spell_stack_hidden_both, comparison, object_id, value}, unit) do
    other = Map.get(unit, :prerequisite_other_unit)

    other != nil and
      condition_met?({@type_spell_stack_hidden, comparison, object_id, value}, unit) == true and
      condition_met?({@type_spell_stack_hidden, comparison, object_id, value}, other) == true
  end

  # 276 both in bounds: type 27 (inside trigger volume `value`) for the unit and for the other unit.
  # The server keeps no trigger volumes, so it never holds.
  defp condition_met?({@type_both_in_volume, _comparison, _object_id, _value}, _unit), do: false

  # 203 all guild group: the player is in a group and every member belongs to the player's guild
  # (type 1). The guild achievements ("... with an all guild group") ask for it.
  defp condition_met?({@type_all_guild_group, comparison, _object_id, _value}, unit) do
    all? =
      with cid when is_integer(cid) <- Map.get(unit, :character_id),
           %{id: gid} <- BezgelorWorld.Guild.Manager.guild_of_type(cid, 1),
           [_, _ | _] = members <- BezgelorWorld.Group.Manager.members(cid) do
        Enum.all?(members, &(gid in BezgelorWorld.Guild.Manager.guild_ids(&1)))
      else
        _ -> false
      end

    equal_only(comparison, all?)
  end

  # 285 threat rank: the unit's place in the other unit's (the caster's) threat list, 1 the
  # highest threat and 0 not on it, compared with `value`. Boss target selectors pick a "preferred"
  # target this way: Equal-or-more 2 (not the top threat), NotEqual 0 (on the list).
  defp condition_met?({@type_threat_rank, comparison, _object_id, value}, unit) do
    table = get_in(unit, [Access.key(:prerequisite_other_unit, %{}), Access.key(:threat_table)]) || %{}

    rank =
      table
      |> Enum.sort_by(fn {_guid, threat} -> -threat end)
      |> Enum.find_index(fn {guid, _} -> guid == Map.get(unit, :guid) end)
      |> then(&if(&1, do: &1 + 1, else: 0))

    compare_value(comparison, rank, value)
  end

  # 48 evading: the unit is a creature going back after giving up a fight (resetting). The 500 %
  # damage of the dungeon wipe timer lasts while its caster is not; read as "you can't do that
  # right now" next to crowd control (77). Players never are.
  defp condition_met?({@type_evading, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :evading?) == true)

  # 271 chance: holds about one time in three (35 %), drawn for each check. Target Acquisition's
  # bonus damage row (tiers 5-9) lands on 32 of 91 hits, whatever the caster's Volatility, the
  # target's auras, the distance or a critical.
  defp condition_met?({@type_one_in_three, comparison, _object_id, _value}, _unit),
    do: equal_only(comparison, :rand.uniform() < 0.35)

  # 63 is self: the unit is the player looking at it (the other unit), so a visual effect shows only
  # to its owner. Without a viewer only the "not" comparison holds.
  defp condition_met?({@type_is_self, comparison, _object_id, _value}, unit) do
    other = Map.get(unit, :prerequisite_other)
    equal_only(comparison, other != nil and other == Map.get(unit, :guid))
  end

  # 230 war party rating: the rating of the player's war party (guild type 3) against the rating of
  # tier `value`, (value + 28) * 50 (tier 0 is 1400, each tier 50 more). Without a war party nothing
  # holds.
  defp condition_met?({@type_warparty_rating, comparison, _object_id, tier}, %{character_id: cid}) when is_integer(cid) do
    case BezgelorWorld.Guild.Manager.guild_of_type(cid, 3) do
      %{rating: rating} -> compare_value(comparison, rating, (tier + 28) * 50)
      _ -> false
    end
  end

  defp condition_met?({@type_warparty_rating, _comparison, _object_id, _tier}, _unit), do: false

  # 251 2v2 rating: the player's personal 2v2 rating (rating type 0) in its current season
  # compared with `value`.
  defp condition_met?({@type_rating_arena_2v2, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :pvp_ratings) || %{}, 0, 0), value)

  # 252 3v3 rating: the player's personal 3v3 rating (rating type 1) in its current season
  # compared with `value`.
  defp condition_met?({@type_rating_arena_3v3, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :pvp_ratings) || %{}, 1, 0), value)

  # 253 5v5 rating: the player's personal 5v5 rating (rating type 2) in its current season
  # compared with `value`.
  defp condition_met?({@type_rating_arena_5v5, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :pvp_ratings) || %{}, 2, 0), value)

  # 254 battleground rating: the player's personal battleground rating (rating type 3) in its current season
  # compared with `value`.
  defp condition_met?({@type_rating_battleground, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :pvp_ratings) || %{}, 3, 0), value)

  # 255 warplot rating: the player's personal warplot rating (rating type 4) in its current season
  # compared with `value`.
  defp condition_met?({@type_rating_warplot, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :pvp_ratings) || %{}, 4, 0), value)

  # 270 loyalty: a player's Cosmic Reward Points (account currency 8; `:loyalty` when the unit
  # carries it, else its account's balance) compared with `value`. Another kind of unit: nothing holds.
  defp condition_met?({@type_loyalty, comparison, _object_id, value}, unit)
       when not is_map_key(unit, :type) or :erlang.map_get(:type, unit) == :player do
    points =
      case {Map.get(unit, :loyalty), Map.get(unit, :account_id)} do
        {n, _} when is_integer(n) -> n
        {_, id} when is_integer(id) -> BezgelorDb.AccountCurrencies.balance(id, BezgelorWorld.Rewards.Tracks.loyalty_currency())
        _ -> 0
      end

    compare_value(comparison, points, value)
  end

  defp condition_met?({@type_loyalty, _comparison, _object_id, _value}, _unit), do: false

  # 293 account currency: the player's balance of AccountCurrencyType `objectId` (`:account_currencies`
  # when the unit carries it, else its account's) compared with `value`. The four essences (15-18) hold
  # what the character holds of its own (CurrencyType 11-14, which the Primal Matrix spends): their
  # balance is the character's. Row 44322, Crimson Essence (15) under 5000, gates "The Primal Matrix"
  # quests (10604, 10605). Another kind of unit: nothing holds.
  defp condition_met?({@type_account_currency, comparison, currency, value}, unit)
       when not is_map_key(unit, :type) or :erlang.map_get(:type, unit) == :player do
    amount =
      case {Map.get(Map.get(unit, :account_currencies) || %{}, currency), Map.get(unit, :account_id), Map.get(unit, :character_id)} do
        {n, _, _} when is_integer(n) -> n
        {_, _, id} when currency in 15..18 and is_integer(id) -> character_essence(id, currency - 4)
        {_, id, _} when is_integer(id) -> BezgelorDb.AccountCurrencies.balance(id, currency)
        _ -> 0
      end

    compare_value(comparison, amount, value)
  end

  defp condition_met?({@type_account_currency, _comparison, _object_id, _value}, _unit), do: false

  # 239 action set: the player's action set `value` (0-3) is unlocked (Equal) or not (NotEqual); `objectId`
  # isn't read and any other comparison is false. Reads `:unlocked_specs` when the unit carries it, else the
  # character's saved action sets. Spell4 67532 "Class - Action Set Unlock - Tier 1" (36091: set 1 not yet
  # unlocked) and rows 36727 / 36728 ("already unlocked Action Set 2 and not Action Set 3").
  defp condition_met?({@type_action_set, comparison, _object_id, index}, %{type: :player} = unit) when index in 0..3,
    do: equal_only(comparison, index in unlocked_specs(unit))

  defp condition_met?({@type_action_set, _comparison, _object_id, _value}, _unit), do: false

  # 128 faction: the unit's faction is Faction2 `value` or one below it (its parents, Faction2.faction2IdParent),
  # Equal, or is not, NotEqual; `objectId` isn't read and any other comparison is false. Row 6505 (NotEqual 365
  # and 174) keeps an effect off the units of two faction families.
  defp condition_met?({@type_faction_within, comparison, _object_id, value}, unit),
    do: equal_only(comparison, BezgelorWorld.Faction.within?(Map.get(unit, :faction), value))

  # 105 spell effect type: the unit is under an effect of Spell4EffectType `objectId` (Equal) or is not
  # (NotEqual); `value` isn't read and any other comparison is false. Read from the effects of the unit's
  # auras (`:auras`); Stealth (83) also from `:stealthed?`. Row 37231 (not Disguise 31, MimicDisguise 100
  # nor DisguiseOutfit 112): "You can't use that; you are wearing a disguise."
  defp condition_met?({@type_effect_type, comparison, effect_type, _value}, unit) do
    active? =
      (effect_type == @effect_stealth and Map.get(unit, :stealthed?, false) == true) or
        Enum.any?(Map.get(unit, :auras) || [], fn spell4_id ->
          Enum.any?(Store.get_spell4_effects(spell4_id), &(Map.get(&1, :effectType, 0) == effect_type))
        end)

    equal_only(comparison, active?)
  end

  # 147 a player in the world: some player of the unit's world meets Prerequisite `objectId` (Equal), or none
  # does (NotEqual) ("There are no players in the world who meet the requirement"); `value` isn't read. The
  # objectIds are other prerequisites (2965-2968, 8327: a path). Read from `:world_players` (the players'
  # units) when the caller gives them, else not handled.
  defp condition_met?({@type_any_player, comparison, prerequisite_id, _value}, %{world_players: players})
       when is_list(players),
       do: equal_only(comparison, Enum.any?(players, &met?(prerequisite_id, &1)))

  defp condition_met?({@type_any_player, _comparison, _object_id, _value}, _unit), do: :unhandled

  # 142 combat result: the CombatResult of the cast's hit on the unit so far (`:combat_result`: 0 Avoid,
  # 1 Critical, 2 Hit; 8 when there is none yet) compared with `value`; `objectId` isn't read. True Shot
  # (36000) and Snake Eyes (83620) have a row for a critical hit (Equal 1) and one for the others (NotEqual 1).
  defp condition_met?({@type_combat_result, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(unit, :combat_result, 8), value)

  # 193 rallied: the instance the player is in brings it to its level (a veteran run, or a rallied normal
  # run), Equal; or does not, NotEqual. Only the comparison is read. The dungeon boss achievements take it
  # OR the dungeon's level band (18938: Stormtalon (Normal) for levels 17-23 or a rallied player).
  defp condition_met?({@type_rallied, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :rallied?, false) == true)

  # 189 realm: the realm's kind compared with `value` (no unit is read). 3 is a test realm: the units
  # shown only there ("PTR Teleportation Console", "Test Crafting Vendor", the Scarns) have Equal 3, and the
  # live game hides them; a live realm is not 0 either ("Ladder to Surface", NotEqual 0, is shown). The
  # realm's kind is `config :bezgelor_world, :realm_kind` (1, a live realm, by default; designed).
  defp condition_met?({@type_realm, comparison, _object_id, value}, _unit),
    do: compare_value(comparison, Application.get_env(:bezgelor_world, :realm_kind, 1), value)

  # 47 under a spell, hidden ones too ("You cannot do that right now"): the unit is under Spell4 `value`
  # (Equal) or not (NotEqual), as type 15, but counting the spells the player is never shown (stack
  # counters: Maul's ranks 10014-10016 take turns, Equal 10014 AND NotEqual 10015). `objectId` (set on 138
  # of 1788 conditions) isn't read.
  defp condition_met?({@type_under_spell_hidden, comparison, _object_id, spell4_id}, unit),
    do: compare_membership(comparison, spell4_id, Map.get(unit, :auras, []))

  # 76 stacks of a spell, hidden ones too ("Requirements not met"): the unit's stack count of Spell4
  # `objectId` compared with `value`, as type 59, counting the spells the player is never shown (Weed-No-Grow
  # Side Effect 6554 against 1 to 9, Nature's Wrath 7174 against 0 and 1).
  # 177 base level: the unit's own level compared with `value`, never the level an instance brings it to
  # (type 1 reads that one first); `objectId` isn't read. The action bar slots unlock by it (ActionSlotPrereq
  # 8235-8238: levels 1, 1, 4, 5; prerequisite 27883, TrueLevel >= 30, gates the knock-downs and roots of
  # 59 creature telegraphs). `:true_level` or `:base_level` when the unit carries one, else `:level`.
  defp condition_met?({@type_base_level, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(unit, :true_level) || Map.get(unit, :base_level) || Map.get(unit, :level, 0), value)

  defp condition_met?({@type_spell_stack_hidden, comparison, spell4_id, value}, unit) do
    stacks = Map.get(unit, :aura_stacks) || stacks_from_auras(unit)
    compare_value(comparison, Map.get(stacks, spell4_id, 0), value)
  end


  # 49 schedule: schedule `value` is running for the unit. Schedules share their ids with the world
  # events (ServerWorldEventState), so it reads the same set as type 18.
  defp condition_met?({@type_schedule, comparison, _object_id, value}, unit),
    do: equal_only(comparison, MapSet.member?(Map.get(unit, :world_events) || MapSet.new(), value))

  # 126 holdout state: the mode of the holdout of PathSoldierEvent `objectId` running in the unit's
  # instance (PlayerPathSoldierEventMode: Inactive 0 when it isn't running, Setup 1, InitialDelay 2,
  # Active 3) is `value`.
  defp condition_met?({@type_holdout_mode, comparison, event_id, value}, unit) do
    mode = get_in(Map.get(unit, :holdouts) || %{}, [event_id, :mode]) || 0
    equal_only(comparison, mode == value)
  end

  # 153 holdout wave: the wave index of the holdout of PathSoldierEvent `objectId` running in the
  # unit's instance (as its status sends it; 0 when it isn't running) compared with `value`.
  defp condition_met?({@type_holdout_wave, comparison, event_id, value}, unit) do
    wave = get_in(Map.get(unit, :holdouts) || %{}, [event_id, :wave]) || 0
    compare_value(comparison, wave, value)
  end

  # 154 holdout running: the holdout of PathSoldierEvent `objectId` is running in the unit's instance
  # (1) or not (0), compared with `value`.
  defp condition_met?({@type_holdout_running, comparison, event_id, value}, unit) do
    running = if Map.has_key?(Map.get(unit, :holdouts) || %{}, event_id), do: 1, else: 0
    equal_only(comparison, running == value)
  end

  # 127 holdout participant: the player takes part in the holdout of PathSoldierEvent `objectId`
  # running in its instance; `value` is not read.
  defp condition_met?({@type_holdout_participant, comparison, event_id, _value}, unit) do
    taking_part =
      case get_in(Map.get(unit, :holdouts) || %{}, [event_id, :participants]) do
        %MapSet{} = ps -> MapSet.member?(ps, Map.get(unit, :guid))
        _ -> false
      end

    equal_only(comparison, taking_part)
  end

  # 30 group near: a unit of a creature of TargetGroup `objectId` (its Creature2 list) stands within
  # `value` m of the unit (`:creature_near`, as type 31).
  defp condition_met?({@type_group_near, comparison, group_id, range}, %{creature_near: near, position: at})
       when is_function(near, 3) do
    held? = Enum.any?(BezgelorData.Paths.target_group_creatures(group_id), &near.(&1, at, range))
    equal_only(comparison, held?)
  end

  defp condition_met?({@type_group_near, comparison, _group_id, _range}, _unit),
    do: equal_only(comparison, false)

  # 292 Primal Matrix node: the player's allocations in PrimalMatrixNode `objectId` (0 when it has
  # none) compared with `value`; only the player itself is checked.
  defp condition_met?({@type_primal_matrix_node, comparison, node_id, value}, %{type: :player} = unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :primal_matrix) || %{}, node_id, 0), value)

  defp condition_met?({@type_primal_matrix_node, _comparison, _node_id, _value}, _unit), do: false

  # 16 ("Distance requirements not met"): the unit's distance (3D) to WorldLocation2 `objectId`
  # against `value`, any comparison; false when the location is unknown or in another world (the
  # location's world must be the unit's).
  defp condition_met?({@type_location_distance, comparison, location_id, value}, unit) do
    with {:ok, wl} <- Store.get_world_location(location_id),
         world when is_integer(world) <- Map.get(unit, :world_id),
         true <- Map.get(wl, :worldId) == world,
         {x, y, z} <- Map.get(unit, :position) do
      d = :math.sqrt(:math.pow(x - wl.position0, 2) + :math.pow(y - wl.position1, 2) + :math.pow(z - wl.position2, 2))
      compare_value(comparison, d, value)
    else
      _ -> false
    end
  end

  # 246 ("Inventory requirement not met"): as ItemOnCharacter (14), the item `value` is held (Equal)
  # or not (NotEqual). The client's scan takes a mask of InventoryLocations (bit = 1 << location):
  # 14 passes 0x303 (0 equipped, 1 bags, 8, 9), 246 passes 0x707, which adds 2 (the bank) and 10;
  # another caller passes 0x406 for bags + bank + 10. The server stores 0 equipped, 1 bags and
  # 2 bank (location 10 is not stored, so it cannot count). Any other comparison is false.
  defp condition_met?({@type_item_in_inventory, comparison, _object_id, item_id}, unit) do
    case item_ids(unit, [0, 1, 2]) do
      nil -> :unhandled
      items -> yes_no(comparison, item_id in items)
    end
  end

  # InSubZone (26): the unit's WorldZone is `value` or inside it.
  defp condition_met?({@type_in_sub_zone, comparison, _object_id, zone_id}, %{
         world_zone_id: current
       })
       when is_integer(current) do
    inside? = zone_id in zone_and_parents(current, 0)

    case comparison do
      @equal -> inside?
      @not_equal -> not inside?
      _ -> false
    end
  end

  # RandomPercent (37): a roll of 1 to 100 against `value`.
  defp condition_met?({@type_random_percent, comparison, _object_id, value}, unit),
    do: compare_value(comparison, Map.get(unit, :random_roll) || :rand.uniform(100), value)

  # QuestObjective (68): objective index `value` of quest `objectId` is complete.
  defp condition_met?({@type_quest_objective, comparison, quest_id, index}, %{quests: log}) do
    complete? = BezgelorWorld.Quest.QuestLog.objective_complete?(log, quest_id, index)

    case comparison do
      @equal -> complete?
      @not_equal -> not complete?
      _ -> false
    end
  end

  # QuestObjective0-5 (22, 23, 33-36): the progress of objective 0-5 of quest `objectId`.
  defp condition_met?({type, comparison, quest_id, value}, %{quests: log})
       when type in @type_quest_objective_progress do
    index = Enum.find_index(@type_quest_objective_progress, &(&1 == type))

    compare_value(
      comparison,
      BezgelorWorld.Quest.QuestLog.objective_progress(log, quest_id, index),
      value
    )
  end

  # 4 Faction ("Faction requirement not met"): the unit's faction Equal / NotEqual `value`; no faction
  # reads as 0.
  defp condition_met?({@type_unit_faction, comparison, _object_id, value}, unit),
    do: equal_only(comparison, (Map.get(unit, :faction) || 0) == value)

  # 5 Reputation ("Reputation requirement not met"): the unit's reputation with Faction2 `objectId`
  # against `value`, any comparison (as a float); none reads as 0.
  defp condition_met?({@type_reputation, comparison, faction_id, value}, unit),
    do: compare_value(comparison, Map.get(Map.get(unit, :reputation) || %{}, faction_id, 0), value)

  # 12 death state: 1 when the unit is dead (a dead or a
  # ghost state), compared Equal / NotEqual with `value`.
  defp condition_met?({@type_death_state, comparison, _object_id, value}, unit),
    do: equal_only(comparison, if(Map.get(unit, :alive?, true), do: 0, else: 1) == value)

  # 38 creature: the unit's Creature2 id (0 for a player) Equal / NotEqual `value`.
  defp condition_met?({@type_creature, comparison, _object_id, value}, unit),
    do: equal_only(comparison, (Map.get(unit, :creature_id) || 0) == value)

  # 39 player: the unit is a player (its unit type 20); `value` is not read.
  defp condition_met?({@type_is_player, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :type) == :player)

  # 56 CC state: the unit's CC slot `value` (CCState 0-27) is held; past 27 nothing is.
  defp condition_met?({@type_cc_state, comparison, _object_id, value}, unit),
    do: equal_only(comparison, value < 28 and value in (Map.get(unit, :cc_states) || []))

  # 86 jumping: the unit's movement flag 0x40 (in the air from a jump).
  defp condition_met?({@type_jumping, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :jumping?, false) == true)

  # 103: the unit has the Spell4Effects `objectId` from the other unit of the check (the effect
  # must come from that caster). With no other unit: Equal fails.
  defp condition_met?({@type_spell_effect_by_other, comparison, effect_id, _value}, unit) do
    other = Map.get(unit, :prerequisite_other)

    from_other? =
      other != nil and
        case Store.get(:spell4_effects, effect_id) do
          {:ok, %{spellId: spell4_id}} -> {spell4_id, other} in (Map.get(unit, :aura_casters) || [])
          _ -> false
        end

    equal_only(comparison, from_other?)
  end

  # 143 difficulty: the world's difficulty (0 normal, 1 veteran) Equal / NotEqual `value`.
  defp condition_met?({@type_difficulty, comparison, _object_id, value}, unit),
    do: equal_only(comparison, world_fact(unit, :world_difficulty, :prerequisite_world_difficulty) == value)

  # 290 prime level: the world's prime level against `value`, any comparison.
  defp condition_met?({@type_prime_level, comparison, _object_id, value}, unit),
    do: compare_value(comparison, world_fact(unit, :prime_level, :prerequisite_prime_level), value)

  # 191 spell: the unit is casting a spell now (Ink Bomb while Ink Shield is cast).
  defp condition_met?({@type_casting, comparison, _object_id, _value}, unit),
    do: equal_only(comparison, Map.get(unit, :casting?, false) == true)

  # SpellEffect102: the Spell4Effects row `objectId` is active on the unit, that is its Spell4 is an
  # aura of the unit.
  defp condition_met?({@type_spell_effect, comparison, effect_id, _value}, unit) do
    active? =
      case Store.get(:spell4_effects, effect_id) do
        {:ok, %{spellId: spell4_id}} -> spell4_id in Map.get(unit, :auras, [])
        _ -> false
      end

    case comparison do
      @equal -> active?
      @not_equal -> not active?
      _ -> false
    end
  end

  # NexusForever PrerequisiteCheckLevel / Race / Class (race and class are on
  # the units quest checks build, see Zone.PlayerQuests).
  defp condition_met?({@type_level, comparison, _object_id, value}, %{level: level})
       when is_integer(level),
       do: compare_value(comparison, level, value)

  defp condition_met?({@type_race, comparison, _object_id, value}, %{race: race})
       when comparison in [@equal, @not_equal] and is_integer(race),
       do: compare_value(comparison, race, value)

  defp condition_met?({@type_class, comparison, _object_id, value}, %{class: class})
       when comparison in [@equal, @not_equal] and is_integer(class),
       do: compare_value(comparison, class, value)

  # OtherPrerequisite: another entry met, or not met with NotEqual. The client
  # (FUN_1404a2100, case 11) negates only for comparison 2 and reads every other
  # comparison, 0 included (22 rows), as Equal; NexusForever fails those.
  # A nested id that names no row (0 in 2457, 2461, ...) is not met: the client
  # looks it up and fails, where met?/2 treats 0 as "no prerequisite".
  defp condition_met?({@type_other_prerequisite, @not_equal, id, _value}, unit),
    do: not nested_met?(id, unit)

  defp condition_met?({@type_other_prerequisite, _comparison, id, _value}, unit),
    do: nested_met?(id, unit)

  # QuestState: the quest's state equal / not equal to the value. Needs the
  # player's quest log on the unit (`:quests`, a `BezgelorWorld.Quest.QuestLog`).
  # As the client reads it (FUN_14049f690 with FUN_1405fbc40): a quest the
  # player doesn't have is state 0, and Botched, Mentioned, Abandoned and
  # Ignored (4-7) count as 0 too, so "Equal 0" means "not taken" (103 quests use
  # it, e.g. the pair 4830/4834 that exclude each other). NexusForever compares
  # the raw state, where a missing quest never equals 0.
  defp condition_met?({@type_quest_state, comparison, quest_id, value}, %{quests: log})
       when comparison in [@equal, @not_equal] do
    state = client_quest_state(BezgelorWorld.Quest.QuestLog.quest_state(log, quest_id))
    if comparison == @equal, do: state == value, else: state != value
  end

  # IsObjectiveActive (NexusForever names the type, no check): the quest (`object`) is
  # Accepted and its objective at index `value` is the one the player is on - unfinished
  # and not held back by a sequential step before it. The three QuestAdvanceObjective rows
  # of Spell4 40566 (quest 7635, steps 1, 3 and 5; prerequisites 14623-14625, value
  # 1, 3, 5) are told apart only by it.
  defp condition_met?({@type_objective_active, comparison, quest_id, value}, %{quests: log})
       when comparison in [@equal, @not_equal] do
    active? = BezgelorWorld.Quest.QuestLog.objective_active?(log, quest_id, value)
    if comparison == @equal, do: active?, else: not active?
  end

  # The checks achievements read (the unit is `BezgelorWorld.Progress.Engine`'s):

  # (BaseFaction 250 is handled with Faction 243 above.)

  # NexusForever PrerequisiteCheckPath: the active path (`value`) equals the
  # unit's; NotEqual (14 rows) as the client reads it (FUN_14049fd50).
  defp condition_met?({@type_path, comparison, _object_id, value}, %{path: path})
       when comparison in [@equal, @not_equal] and is_integer(path),
       do: compare_value(comparison, path, value)

  # AchievementState (WildStar64.exe 0x14049f770, case 7 of 0x1404a2100): the completion of
  # achievement `objectId` (1 completed, 0 not) compared with `value`: Equal ==, NotEqual !=,
  # any other comparison false. 397 of the 1096 conditions are "== 0" (not completed):
  # "Learning Your Trades" (9019, 9022, 9023, 9024) is for characters without any Novice
  # tradeskill achievement. NexusForever's check ignores `value` and reads Equal as completed.
  defp condition_met?({@type_achievement_state, comparison, achievement_id, value}, %{
         achievements: done
       })
       when comparison in [@equal, @not_equal] do
    completed = if achievement_id in done, do: 1, else: 0
    compare_value(comparison, completed, value)
  end

  # NexusForever PrerequisiteCheckPurchasedTitle: the title `objectId` is (not) owned.
  defp condition_met?({@type_purchased_title, comparison, title_id, _value}, %{titles: titles})
       when comparison in [@equal, @not_equal],
       do: compare_membership(comparison, title_id, titles)

  # WorldRequirement (not in NexusForever): the unit is (not) in the World
  # `objectId`. Achievements use it to keep a kill count out of instances and
  # battlegrounds; only the first world of an entry is read.
  defp condition_met?({@type_world, comparison, world_id, _value}, %{world_id: current})
       when comparison in [@equal, @not_equal] and is_integer(current),
       do: compare_value(comparison, current, world_id)

  defp condition_met?({type, _comparison, _object_id, _value}, _unit) do
    Logger.debug("Unhandled prerequisite type #{type}")
    :unhandled
  end

  # A WorldZone and the zones it is inside (parentZoneId), the zone itself first.
  defp zone_and_parents(0, _depth), do: []
  defp zone_and_parents(_zone_id, 16), do: []

  defp zone_and_parents(zone_id, depth) do
    case Store.get(:zones, zone_id) do
      {:ok, %{parent_zone_id: parent}} when is_integer(parent) and parent > 0 ->
        [zone_id | zone_and_parents(parent, depth + 1)]

      _ ->
        [zone_id]
    end
  end

  # The item ids on the character: `:items` (a set), else the saved inventory of `:character_id`.
  defp item_ids(unit), do: item_ids(unit, [0, 1])

  # The item ids in the InventoryLocations given (0 equipped, 1 bags, 2 bank). A unit's
  # `:items` are its equipped and bag items, `:bank_items` its bank, `:satchel_items` the
  # items its supply satchel holds.
  #
  # The supply satchel counts with the bags or the bank: the client's scan (bit 1 or 2 of
  # its location mask, so both 14 and 246) also answers yes when the item's satchel slot
  # (the index the item record carries at +0x1c8) has a non-zero amount in the satchel's
  # counts, a separate table of the inventory, not a bag.
  defp item_ids(%{items: items} = unit, locations) do
    items = if 2 in locations, do: Enum.concat(items, Map.get(unit, :bank_items) || []), else: items
    if satchel?(locations), do: Enum.concat(items, Map.get(unit, :satchel_items) || []), else: items
  end

  defp item_ids(%{character_id: id}, locations) when is_integer(id) do
    model = BezgelorWorld.Inventory.load(id)

    held =
      for {location, bag} <- model.bags,
          location in locations,
          {_index, item} <- bag.items,
          into: MapSet.new(),
          do: item.item_id

    if satchel?(locations), do: MapSet.union(held, satchel_item_ids(id)), else: held
  end

  defp item_ids(_unit, _locations), do: nil

  defp satchel?(locations), do: 1 in locations or 2 in locations

  # The items whose supply satchel material the character holds (amount above 0).
  defp satchel_item_ids(character_id) do
    for {material_id, _amount} <- BezgelorDb.Tradeskills.satchel(character_id),
        %{item2IdStatRevolution: item} when item > 0 <- [BezgelorData.Tradeskills.material(material_id)],
        into: MapSet.new(),
        do: item
  end

  # How many of item `item_id` the unit carries (each stack its quantity, at least 1):
  # `:item_counts`, else the character's equipped items and bags.
  defp item_count(%{item_counts: counts}, item_id), do: Map.get(counts, item_id, 0)

  defp item_count(%{character_id: id}, item_id) when is_integer(id) do
    model = BezgelorWorld.Inventory.load(id)

    for {location, bag} <- model.bags,
        location in [0, 1],
        {_index, item} <- bag.items,
        item.item_id == item_id,
        reduce: 0,
        do: (n -> n + max(Map.get(item, :quantity) || 1, 1))
  end

  defp item_count(_unit, _item_id), do: nil

  # The PetFlair ids the player has unlocked: `:pet_flairs`, else the character's saved ones.
  defp pet_flair_ids(%{pet_flairs: ids}), do: ids
  defp pet_flair_ids(%{character_id: id}) when is_integer(id), do: BezgelorDb.PetCustomisations.flairs(id)
  defp pet_flair_ids(_unit), do: nil

  # A unit without :aura_stacks: each aura it lists counts 1.
  defp stacks_from_auras(unit) do
    unit |> Map.get(:auras, []) |> Enum.uniq() |> Map.new(&{&1, 1})
  end

  defp nested_met?(id, _unit) when id in [0, nil], do: false
  defp nested_met?(id, unit), do: met?(id, unit)

  defp client_quest_state(state) when state in [1, 2, 3], do: state
  defp client_quest_state(_state), do: 0

  # Is the other unit within PositionalRequirement `id`'s cone round the unit? nil when it can't
  # be told (no other unit, no position or yaw, no row). Flags bit 0 swaps the two units.
  defp positioned?(unit, %{position: _, rotation: _} = other, id) do
    with %{angleCenter: center, angleRange: range} = row <- Store.positional_requirement(id),
         {ref, pos} = if(Bitwise.band(Map.get(row, :flags, 0), 1) == 1, do: {other, unit}, else: {unit, other}),
         %{position: {rx, _, rz}, rotation: {yaw, _, _}} when is_number(yaw) <- ref,
         %{position: {px, _, pz}} <- pos do
      bearing = (:math.atan2(rx - px, rz - pz) - yaw) * 180 / :math.pi()
      angle_apart(bearing, center) <= range / 2
    else
      _ -> nil
    end
  end

  defp positioned?(_unit, _other, _id), do: nil

  defp angle_apart(a, b) do
    d = :math.fmod(a - b, 360.0)
    d = if d < 0, do: d + 360.0, else: d
    min(d, 360.0 - d)
  end

  defp node_faction?(faction),
    do: match?({:ok, %{faction2IdParent: @harvesting_nodes}}, BezgelorData.Store.get_faction2(faction))

  defp in_target_group?(unit, group) do
    case BezgelorData.Store.get(:target_groups, group) do
      {:ok, %{type: @faction_group} = row} ->
        faction = Map.get(unit, :faction)
        faction not in [nil, 0] and faction in for(i <- 0..6, do: Map.get(row, :"data#{i}", 0))

      _ ->
        creature_id = Map.get(unit, :creature_id)
        is_integer(creature_id) and creature_id in BezgelorData.Paths.target_group_creatures(group)
    end
  end

  defp compare_membership(@equal, object_id, set), do: object_id in set
  defp compare_membership(@not_equal, object_id, set), do: object_id not in set
  defp compare_membership(_comparison, _object_id, _set), do: :unhandled

  # A disabled item (flags 0x4000) reads the flags of its stand-in, Item2 74201 (GameFormula 1214),
  # which have bit 0: it counts with its power level.
  defp item_tradeskill_level(item) do
    flags = Map.get(item, :flags) || 0

    if Bitwise.band(flags, 0x4000) != 0 or Bitwise.band(flags, 1) == 1,
      do: Map.get(item, :power_level) || 0,
      else: max(Map.get(item, :required_level) || 0, 1)
  end

  # A path mission of `episode` that counts towards its total (pathMissionFlags without 0x40).
  defp counted_mission?(id, episode) do
    case BezgelorData.Store.get(:path_missions, id) do
      {:ok, %{pathEpisodeId: ^episode} = row} -> Bitwise.band(Map.get(row, :pathMissionFlags) || 0, 0x40) == 0
      _ -> false
    end
  end

  defp equal_only(@equal, held?), do: held?
  defp equal_only(@not_equal, held?), do: not held?
  defp equal_only(_comparison, _held?), do: false
  # The client's shared tail for yes/no checks (0x1404a22ec): Equal the answer, NotEqual its
  # negation, any other comparison false.
  defp yes_no(@equal, answer), do: answer
  defp yes_no(@not_equal, answer), do: not answer
  defp yes_no(_comparison, _answer), do: false
  # The zone's residence, when the other unit belongs to it, with the player's character id.
  defp other_residence(unit) do
    with cid when is_integer(cid) <- Map.get(unit, :character_id),
         %{residence_id: rid} when is_integer(rid) <- Map.get(unit, :prerequisite_other_unit),
         %{id: ^rid} = residence <- Map.get(unit, :zone_residence) do
      {residence, cid}
    else
      _ -> nil
    end
  end

  defp compare_value(@equal, actual, value), do: actual == value
  defp compare_value(@not_equal, actual, value), do: actual != value
  defp compare_value(@greater_or_equal, actual, value), do: actual >= value
  defp compare_value(@greater, actual, value), do: actual > value
  defp compare_value(@less_or_equal, actual, value), do: actual <= value
  defp compare_value(@less, actual, value), do: actual < value
  defp compare_value(_comparison, _actual, _value), do: :unhandled

  defp unlocked_specs(%{unlocked_specs: specs}) when is_list(specs), do: specs

  defp unlocked_specs(%{character_id: id}) when is_integer(id) do
    BezgelorDb.ActionSets.load(id).unlocked_specs
  rescue
    _ -> [0]
  end

  defp unlocked_specs(_unit), do: [0]

  defp character_essence(character_id, currency_type) do
    BezgelorDb.Inventory.get_currency(character_id, BezgelorDb.Inventory.currency_field(currency_type))
  rescue
    _ -> 0
  end


  # Band 4 alone: a full meter. Otherwise the first threshold the percent doesn't pass gives the
  # band (a 0 threshold stops the list and lets every band from there up to 4 hold).
  defp hazard_band?(meter, max, _row, 4), do: meter == max
  defp hazard_band?(meter, max, row, band) do
    percent = meter / max * 100.0
    thresholds = [row[:meterThreshold00], row[:meterThreshold01], row[:meterThreshold02]]

    {low, high} =
      thresholds
      |> Enum.with_index()
      |> Enum.reduce_while({3, 4}, fn
        {t, i}, _ when t in [nil, 0, 0.0] -> {:halt, {i, 4}}
        {t, i}, acc -> if percent <= t, do: {:halt, {i, i}}, else: {:cont, acc}
      end)

    band >= low and band <= high
  end
end
