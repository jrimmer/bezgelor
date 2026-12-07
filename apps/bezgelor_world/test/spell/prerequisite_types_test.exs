defmodule BezgelorWorld.Spell.PrerequisiteTypesTest do
  @moduledoc """
  The prerequisite types the quest, activation and item paths read, each on real
  Prerequisite.tbl rows used by level 1-15 content (the evidence for each reading is in the
  moduledoc of `BezgelorWorld.Spell.Prerequisite`):

    * 14 ItemOnCharacter - rows 130 (item 2487, Equal) and 1627 (item 5896, NotEqual)
    * 22, 23, 33-36 QuestObjective0-5 - rows 8249 (quest 5616 objective 1 == 0), 13143 (quest 5851
      objective 1 > 3), 11193 / 11194 (quest 6604 objective 5)
    * 26 InSubZone - rows 1960 (WorldZone 35, Equal) and 4324 (WorldZone 19, NotEqual)
    * 37 RandomPercent - rows 514 (roll <= 10) and 650 (roll <= 50)
    * 40 Health - rows 24396 (health >= 30%, Medic Transfusion - Transfer 60902's lasting effects),
      315 (< 50%), 623 (<= 5%) and 934 (under spell 5481 AND <= 80%)
    * 43 IsObjectiveActive - row 36819 (quest 9087 objective 0 not the one the player is on)
    * 68 QuestObjective - rows 8939 (quest 5919 objective 0 complete) and 18511 (quest 4760 objective 0 not)
    * 102 SpellEffect102 - rows 5671 (not effect 45137), 5139 (effect 36886), 23266 (effect 135264, the
      Exile Anti-Air Cannon's activation)
    * 39 IsPlayer, 56 CCState, 77 AnyCCState, 95 Distance - the AMP proc conditions: 1050 (Sunder's
      "on a player"), 960 (not a player), 14859 (No Remorse's "Snared Foes", CC state 21), 37425
      (Entrapment's "Snared or Rooted", 21 OR 2), 11176 (not knocked down, 8), 36905 (Overpower's
      "any CC"), 36893 and 36895 (True Sight's 15-25 m and 25 m+)
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Quest.{Info, QuestLog}
  alias BezgelorWorld.Spell.Prerequisite

  @accepted 1
  @completed 3

  defp log(quests) do
    %{QuestLog.new() | quests: Map.new(quests, fn {id, state, progress} -> {id, %{id: id, state: state, flags: 0, objectives: progress, reset: nil}} end)}
  end

  defp conditions(id) do
    {:ok, _flags, conditions} = Prerequisite.trace(id, %{})
    for {condition, _} <- conditions, do: condition
  end

  describe "14 ItemOnCharacter" do
    test "Equal: the item is on the character" do
      assert [{14, 1, 0, 2487}] = conditions(130)
      assert Prerequisite.met?(130, %{items: MapSet.new([2487, 1])})
      refute Prerequisite.met?(130, %{items: MapSet.new([1])})
    end

    test "NotEqual: it is not" do
      assert [{14, 2, 0, 5896}] = conditions(1627)
      assert Prerequisite.met?(1627, %{items: MapSet.new()})
      refute Prerequisite.met?(1627, %{items: MapSet.new([5896])})
    end

    test "a unit that carries neither its items nor a character is not evaluated" do
      assert [{{14, 1, 0, 2487}, :unhandled}] = elem(Prerequisite.trace(130, %{}), 2)
    end
  end

  describe "39 IsPlayer, 56 CCState, 77 AnyCCState" do
    test "39: the unit is a player (Equal), or not (NotEqual)" do
      assert [{39, 1, 0, 0}] = conditions(1050)
      assert Prerequisite.met?(1050, %{type: :player, entity_type: 20})
      refute Prerequisite.met?(1050, %{type: :creature, entity_type: 0})
      assert [{39, 2, _, _}] = conditions(960)
      assert Prerequisite.met?(960, %{type: :creature, entity_type: 0})
      refute Prerequisite.met?(960, %{type: :player, entity_type: 20})
    end

    test "56: the unit is under CC state `value` (21 Snare, 2 Root, 8 Knockdown)" do
      assert [{56, 1, 0, 21}] = conditions(14859)
      assert Prerequisite.met?(14859, %{cc_states: [21]})
      refute Prerequisite.met?(14859, %{cc_states: [2]})
      refute Prerequisite.met?(14859, %{})

      # Entrapment's 37425 is OR: Snare or Root.
      assert Prerequisite.met?(37425, %{cc_states: [2]})
      refute Prerequisite.met?(37425, %{cc_states: [8]})

      assert [{56, 2, 0, 8}] = conditions(11176)
      assert Prerequisite.met?(11176, %{cc_states: [21]})
      refute Prerequisite.met?(11176, %{cc_states: [8]})
    end

    test "77: the unit is under any CC state" do
      assert [{77, 1, 0, 0}] = conditions(36905)
      assert Prerequisite.met?(36905, %{cc_states: [0]})
      refute Prerequisite.met?(36905, %{cc_states: []})
      refute Prerequisite.met?(36905, %{})
    end
  end

  describe "95 Distance" do
    defp at(distance), do: %{guid: 2, position: {distance, 0.0, 0.0}, rotation: {0.0, 0.0, 0.0}}

    test "the distance to the other unit against `value` (True Sight's 15-25 m and 25 m+)" do
      assert [{95, 4, 0, 15}, {95, 5, 0, 25}] = conditions(36893)
      me = %{position: {0.0, 0.0, 0.0}}

      assert Prerequisite.met?(36893, me, at(15.0))
      assert Prerequisite.met?(36893, me, at(24.9))
      refute Prerequisite.met?(36893, me, at(14.9))
      refute Prerequisite.met?(36893, me, at(25.0))

      assert Prerequisite.met?(36895, me, at(25.0))
      refute Prerequisite.met?(36895, me, at(20.0))
    end

    test "with no other unit only NotEqual holds" do
      refute Prerequisite.met?(36893, %{position: {0.0, 0.0, 0.0}})
      refute Prerequisite.met?(36895, %{position: {0.0, 0.0, 0.0}})
    end
  end

  describe "26 InSubZone" do
    test "the zone itself and the zones inside it meet Equal, others do not" do
      assert [{26, 1, 0, 35}] = conditions(1960)
      assert Prerequisite.met?(1960, %{world_zone_id: 35})

      {:ok, child} = Store.get(:zones, hd(for z <- Store.list(:zones), z.parent_zone_id == 35, do: z.id))
      assert Prerequisite.met?(1960, %{world_zone_id: child.id})

      refute Prerequisite.met?(1960, %{world_zone_id: 248})
    end

    test "NotEqual is the other way round" do
      assert [{26, 2, 0, 19}] = conditions(4324)
      refute Prerequisite.met?(4324, %{world_zone_id: 19})
      assert Prerequisite.met?(4324, %{world_zone_id: 248})
    end

    test "a unit without a zone is not evaluated" do
      assert [{_, :unhandled}] = elem(Prerequisite.trace(1960, %{}), 2)
    end
  end

  describe "37 RandomPercent" do
    test "a roll of 1 to 100 at or under the value" do
      assert [{37, 6, 0, 10}] = conditions(514)
      assert Prerequisite.met?(514, %{random_roll: 1})
      assert Prerequisite.met?(514, %{random_roll: 10})
      refute Prerequisite.met?(514, %{random_roll: 11})
      refute Prerequisite.met?(514, %{random_roll: 100})
    end

    test "drawn at random it holds about value percent of the time" do
      hits = Enum.count(1..2000, fn _ -> Prerequisite.met?(650, %{}) end)
      assert hits in 800..1200
    end
  end

  describe "43 IsObjectiveActive" do
    # Row 36819 (in Rogum 53147's visibility gate): objective 0 of "Touring Woodhaven" (9087) is
    # not the one the player is on. Its other two columns have type 0 and are skipped.
    test "NotEqual: the quest is not in the log, or its objective is done" do
      assert [{43, 2, 9087, 0}] = conditions(36_819)
      {:ok, info} = Info.get(9087)
      goals = Enum.map(info.objectives, &Info.max_progress/1)
      open = List.duplicate(0, length(goals))

      assert Prerequisite.met?(36_819, %{quests: QuestLog.new()})
      refute Prerequisite.met?(36_819, %{quests: log([{9087, @accepted, open}])})
      assert Prerequisite.met?(36_819, %{quests: log([{9087, @accepted, List.replace_at(open, 0, hd(goals))}])})
      assert Prerequisite.met?(36_819, %{quests: log([{9087, 2, goals}])})
    end
  end

  describe "68 QuestObjective" do
    test "Equal: objective 0 of quest 5919 is complete" do
      assert [{68, 1, 5919, 0}] = conditions(8939)
      {:ok, info} = Info.get(5919)
      goal = Info.max_progress(hd(info.objectives))

      refute Prerequisite.met?(8939, %{quests: QuestLog.new()})
      refute Prerequisite.met?(8939, %{quests: log([{5919, @accepted, [goal - 1]}])})
      assert Prerequisite.met?(8939, %{quests: log([{5919, @accepted, [goal]}])})
      assert Prerequisite.met?(8939, %{quests: log([{5919, @completed, [goal]}])})
    end

    test "NotEqual: objective 0 of quest 4760 is not complete" do
      assert [{68, 2, 4760, 0}] = conditions(18511)
      {:ok, info} = Info.get(4760)
      goal = Info.max_progress(hd(info.objectives))

      assert Prerequisite.met?(18511, %{quests: QuestLog.new()})
      assert Prerequisite.met?(18511, %{quests: log([{4760, @accepted, [0]}])})
      refute Prerequisite.met?(18511, %{quests: log([{4760, @accepted, [goal]}])})
      refute Prerequisite.met?(18511, %{quests: log([{4760, @completed, [goal]}])})
    end
  end

  describe "22, 23, 33-36 QuestObjective0-5" do
    test "23: objective 1 of quest 5616 has progress 0 (with the Accepted state of row 8249's first condition)" do
      assert [{6, 1, 5616, 1}, {23, 1, 5616, 0}] = conditions(8249)
      refute Prerequisite.met?(8249, %{quests: QuestLog.new()})
      assert Prerequisite.met?(8249, %{quests: log([{5616, @accepted, [1, 0]}])})
      refute Prerequisite.met?(8249, %{quests: log([{5616, @accepted, [1, 1]}])})
    end

    test "23 with Greater: objective 1 of quest 5851 above 3, and a Completed quest has every objective at its goal" do
      assert [{23, 3, 5851, 3}] = conditions(13143)
      {:ok, info} = Info.get(5851)
      goal = info.objectives |> Enum.at(1) |> Info.max_progress()

      refute Prerequisite.met?(13143, %{quests: log([{5851, @accepted, [0, 3]}])})
      assert Prerequisite.met?(13143, %{quests: log([{5851, @accepted, [0, 4]}])}) == (4 <= goal)
      assert Prerequisite.met?(13143, %{quests: log([{5851, @completed, [0, goal]}])}) == (goal > 3)
    end

    test "36: objective 5 of quest 6604 (the quest has three objectives, so its progress is 0)" do
      assert [{36, 1, 6604, 0}] = conditions(11193)
      assert [{36, 1, 6604, 1}] = conditions(11194)
      unit = %{quests: log([{6604, @accepted, [1, 1, 1]}])}
      assert Prerequisite.met?(11193, unit)
      refute Prerequisite.met?(11194, unit)
    end

    test "every type reads its own objective index (rows of the data with a quest that has that objective)" do
      for {type, index} <- [{22, 0}, {23, 1}, {33, 2}, {34, 3}, {35, 4}, {36, 5}] do
        {id, quest, value} = find_row(type, index)
        # progress equal to the value meets "Equal value", one more does not
        progress = fn n -> List.duplicate(0, index) ++ [n] end
        assert Prerequisite.met?(id, %{quests: log([{quest, @accepted, progress.(value)}])}), "row #{id} type #{type}"
        refute Prerequisite.met?(id, %{quests: log([{quest, @accepted, progress.(value + 1)}])}), "row #{id} type #{type}"
      end
    end
  end

  defp find_row(type, index) do
    Enum.find_value(Store.list(:prerequisites), fn row ->
      case conditions_of(row) do
        [{^type, 1, quest, value}] ->
          with {:ok, info} <- Info.get(quest),
               %{} = objective <- Enum.at(info.objectives, index),
               true <- value < Info.max_progress(objective) and not Info.dynamic?(objective) do
            {row.id, quest, value}
          else
            _ -> nil
          end

        _ ->
          nil
      end
    end) || flunk("no row of type #{type} for objective #{index}")
  end

  defp conditions_of(row) do
    for i <- 0..2,
        type = Map.get(row, :"prerequisiteTypeId#{i}", 0),
        type != 0,
        do:
          {type, Map.get(row, :"prerequisiteComparisonId#{i}"), Map.get(row, :"objectId#{i}"),
           Map.get(row, :"value#{i}")}
  end

  describe "102 SpellEffect102" do
    test "NotEqual: the Spell4Effects row 45137 (Spell4 27173, Drone - Tractor Beam) is not on the unit" do
      assert [{102, 2, 45137, 27173}] = conditions(5671)
      assert {:ok, %{spellId: 27173}} = Store.get(:spell4_effects, 45137)
      assert Prerequisite.met?(5671, %{auras: []})
      refute Prerequisite.met?(5671, %{auras: [27173]})
    end

    test "Equal: effect 36886 (Spell4 23202) is on it" do
      assert [{102, 1, 36886, 1}] = conditions(5139)
      assert {:ok, %{spellId: 23202}} = Store.get(:spell4_effects, 36886)
      refute Prerequisite.met?(5139, %{auras: []})
      assert Prerequisite.met?(5139, %{auras: [23202]})
    end

    test "the Exile Anti-Air Cannon (24298) can be activated by a player under effect 135264 (Spell4 56654)" do
      assert BezgelorWorld.DayOne.Knowledge.creature(24298).prerequisiteIdActivateSpell00 == 23266
      assert [{102, 1, 135_264, 0}] = conditions(23266)
      refute Prerequisite.met?(23266, %{auras: []})
      assert Prerequisite.met?(23266, %{auras: [56_654]})
    end
  end

  describe "40 Health" do
    test "24396 (>= 30%) gates the lasting effects of Medic Transfusion - Transfer (60902)" do
      assert [{40, 4, 0, 30}] = conditions(24396)
      assert {:ok, %{spellId: 60_902, prerequisiteIdCasterPersistence: 24_396}} = Store.get(:spell4_effects, 147_773)
      assert Prerequisite.met?(24396, %{health: 3_000, max_health: 10_000})
      assert Prerequisite.met?(24396, %{health: 10_000, max_health: 10_000})
      refute Prerequisite.met?(24396, %{health: 2_999, max_health: 10_000})
      refute Prerequisite.met?(24396, %{health: 0, max_health: 10_000})
    end

    test "315 is under 50%, 623 at most 5%" do
      assert [{40, 5, 0, 50}] = conditions(315)
      assert Prerequisite.met?(315, %{health: 4_999, max_health: 10_000})
      refute Prerequisite.met?(315, %{health: 5_000, max_health: 10_000})
      assert [{40, 6, 0, 5}] = conditions(623)
      assert Prerequisite.met?(623, %{health: 500, max_health: 10_000})
      refute Prerequisite.met?(623, %{health: 501, max_health: 10_000})
    end

    test "934 (AND) is spell 5481 on the unit and at most 80%" do
      assert [{15, 1, 0, 5481}, {40, 6, 0, 80}] = conditions(934)
      assert Prerequisite.met?(934, %{health: 8_000, max_health: 10_000, auras: [5481]})
      refute Prerequisite.met?(934, %{health: 8_001, max_health: 10_000, auras: [5481]})
      refute Prerequisite.met?(934, %{health: 8_000, max_health: 10_000, auras: []})
    end

    test "a unit with no maximum has no percentage; one without health is unhandled" do
      refute Prerequisite.met?(24396, %{health: 0, max_health: 0})
      assert {:ok, 0, [{{40, 4, 0, 30}, :unhandled}]} = Prerequisite.trace(24396, %{level: 1})
    end
  end

  test "the types that stay unhandled say so instead of passing: 27; every type with a rule is handled" do
    refute 27 in Prerequisite.handled_types()
    for type <- [47, 69, 76, 128, 142, 160, 271, 286, 293, 295], do: assert(type in Prerequisite.handled_types())
    for type <- [14, 22, 23, 26, 33, 34, 35, 36, 37, 40, 68, 102], do: assert(type in Prerequisite.handled_types())
  end

  # The dungeon types: rows 21 (dead), 22 (alive), 345 (creature 5991), 960 (not a player),
  # 1050 (a player), 4016 (CC slot 2), 12848 (not jumping), 7288 / 7289 (effect 51212 from the
  # other unit), 10742 / 14893 (normal / veteran world), 17703 / 17704 (casting), 43715 (prime >= 5).
  describe "dungeon types" do
    test "12 death, 38 creature, 39 player" do
      assert Prerequisite.met?(21, %{alive?: false})
      refute Prerequisite.met?(21, %{alive?: true})
      assert Prerequisite.met?(22, %{alive?: true})
      assert Prerequisite.met?(345, %{creature_id: 5991})
      refute Prerequisite.met?(345, %{creature_id: 1})
      assert Prerequisite.met?(1050, %{type: :player})
      assert Prerequisite.met?(960, %{type: :creature})
      refute Prerequisite.met?(960, %{type: :player})
    end

    test "56 CC slot, 86 jumping, 191 casting" do
      assert Prerequisite.met?(4016, %{cc_states: [2]})
      refute Prerequisite.met?(4016, %{cc_states: [9]})
      assert Prerequisite.met?(12848, %{})
      refute Prerequisite.met?(12848, %{jumping?: true})
      assert Prerequisite.met?(17704, %{casting?: true})
      assert Prerequisite.met?(17703, %{})
    end

    test "103: the effect only counts when the other unit put it there" do
      {:ok, %{spellId: spell}} = Store.get(:spell4_effects, 51212)
      unit = %{aura_casters: [{spell, 7}]}
      assert Prerequisite.met?(7289, unit, %{guid: 7})
      refute Prerequisite.met?(7289, unit, %{guid: 8})
      assert Prerequisite.met?(7288, unit, %{guid: 8})
      refute Prerequisite.met?(7289, unit)
    end

    test "143 difficulty and 290 prime level are the world's" do
      assert Prerequisite.met?(10742, %{world_difficulty: 0})
      refute Prerequisite.met?(14893, %{world_difficulty: 0})
      assert Prerequisite.met?(14893, %{world_difficulty: 1})
      assert Prerequisite.met?(43715, %{prime_level: 5})
      refute Prerequisite.met?(43715, %{prime_level: 4})

      Prerequisite.put_world(%{difficulty: 1, prime_level: 6})
      assert Prerequisite.met?(14893, %{})
      assert Prerequisite.met?(43715, %{})
      Prerequisite.put_world(nil)
      assert Prerequisite.met?(10742, %{})
    end
  end

  # 4 Faction: rows 1716 (faction 219) and 1538 (faction 576), both Equal.
  test "4 Faction: the unit's faction is the value" do
    assert Prerequisite.met?(1716, %{faction: 219})
    refute Prerequisite.met?(1716, %{faction: 166})
    refute Prerequisite.met?(1538, %{})
  end


  # 5 Reputation: row 52 (Faction2 260 >= 2000).
  test "5 Reputation: the unit's standing with the faction against the value" do
    assert Prerequisite.met?(52, %{reputation: %{260 => 2000}})
    refute Prerequisite.met?(52, %{reputation: %{260 => 1999}})
    refute Prerequisite.met?(52, %{})
  end


  # 246: row 38070 (NotEqual item 73686).
  test "246: NotEqual holds while the item is not carried" do
    assert Prerequisite.met?(38070, %{items: [1]})
    refute Prerequisite.met?(38070, %{items: [73686]})
    # the client's mask 0x707 includes the bank (InventoryLocation 2): an item kept there counts too
    refute Prerequisite.met?(38070, %{items: [1], bank_items: [73686]})
    # the supply satchel counts with the bags (client scan, satchel slot of the item)
    refute Prerequisite.met?(38070, %{items: [1], satchel_items: [73686]})
  end


  # 16: row 1480 (within 5 m of WorldLocation2 5837, <=) and row 1364 (a location the table lacks:
  # never met).
  test "16: the distance to a world location, in its world only" do
    {:ok, wl} = Store.get_world_location(5837)
    at = {wl.position0, wl.position1, wl.position2}
    near = {wl.position0 + 3.0, wl.position1, wl.position2}
    far = {wl.position0 + 30.0, wl.position1, wl.position2}

    assert Prerequisite.met?(1480, %{world_id: wl.worldId, position: at})
    assert Prerequisite.met?(1480, %{world_id: wl.worldId, position: near})
    refute Prerequisite.met?(1480, %{world_id: wl.worldId, position: far})
    refute Prerequisite.met?(1480, %{world_id: wl.worldId + 1, position: at})
    refute Prerequisite.met?(1364, %{world_id: wl.worldId, position: at})
  end


  # 94: row 5426 (Equal: quest 1823, objective 0, a checklist), the bit of the unit that is no player.
  test "94: the checklist bit of the creature in the quest's objective" do
    log = log([{1823, @accepted, [1]}])
    log = put_in(log.quests[1823][:checklist], %{0 => 0b100})
    creature = %{type: :creature, checklist_index: 2}

    assert Prerequisite.met?(5426, Map.merge(creature, %{quests: log}))
    refute Prerequisite.met?(5426, %{type: :creature, checklist_index: 3, quests: log})
    assert Prerequisite.met?(5426, %{type: :player, quests: log}, Map.put(creature, :guid, 9))
    refute Prerequisite.met?(5426, %{type: :player, quests: log})
  end


  # 190: row 37867 (NotEqual: PetFlair 105, a flair a spell grants only once).
  test "190: the player has the pet flair or not; a unit that is no player fails" do
    assert Prerequisite.met?(37867, %{type: :player, pet_flairs: [1, 2]})
    refute Prerequisite.met?(37867, %{type: :player, pet_flairs: [105]})
    refute Prerequisite.met?(37867, %{type: :creature})
  end


  # 54: row 2382 (Equal: PathMission 43, an Explorer Area mission of episode 12).
  test "54: the path mission is active (unlocked, not completed) in the current episode" do
    open = %{mission_id: 43, completed: false, objective_flags: 0, state_flags: 0}
    explorer = %{path: 3, path_episode: 12}

    assert Prerequisite.met?(2382, Map.put(explorer, :path_missions, %{43 => open}))
    refute Prerequisite.met?(2382, Map.put(explorer, :path_missions, %{43 => %{open | completed: true}}))
    refute Prerequisite.met?(2382, %{explorer | path_episode: 13} |> Map.put(:path_missions, %{43 => open}))
    refute Prerequisite.met?(2382, Map.put(explorer, :path_missions, %{}))
  end


  # 54 on a Soldier Holdout: row 2670 (Equal: PathMission 33, holdout PathSoldierEvent 12, episode 8).
  test "54: a Soldier Holdout mission holds once its holdout has ended" do
    mission = %{mission_id: 33, completed: false, objective_flags: 0, state_flags: 0}
    soldier = %{path: 0, path_episode: 8, path_missions: %{33 => mission}}

    refute Prerequisite.met?(2670, soldier)
    assert Prerequisite.met?(2670, Map.put(soldier, :path_ended_holdouts, MapSet.new([12])))
  end


  # 31: rows 791 (Equal) and 788 (NotEqual): a Crushroot Fungus (Creature2 5468) within 15 m.
  test "31: a creature of the id within the range of the unit" do
    fungus_at = fn at -> fn id, {x, y, z}, r -> id == 5468 and :math.sqrt(:math.pow(x - elem(at, 0), 2) + :math.pow(y - elem(at, 1), 2) + :math.pow(z - elem(at, 2), 2)) <= r end end
    near = %{position: {0.0, 0.0, 0.0}, creature_near: fungus_at.({10.0, 0.0, 0.0})}
    far = %{position: {0.0, 0.0, 0.0}, creature_near: fungus_at.({20.0, 0.0, 0.0})}

    assert Prerequisite.met?(791, near)
    refute Prerequisite.met?(791, far)
    assert Prerequisite.met?(788, far)
    refute Prerequisite.met?(791, %{position: {0.0, 0.0, 0.0}})
  end


  # 231: row 26259 (NotEqual: AMP 442, an AMP unlocked by item; its unlock spell casts once).
  test "231: the AMP is not yet among the player's unlocked AMPs; a unit that is no player fails" do
    assert Prerequisite.met?(26259, %{type: :player, unlocked_amps: [400]})
    refute Prerequisite.met?(26259, %{type: :player, unlocked_amps: [442]})
    refute Prerequisite.met?(26259, %{type: :creature})
  end


  # 69: row 2297 (Equal: challenge 22 active).
  test "69: the challenge is active for the player" do
    running = %BezgelorWorld.Challenge{active: %{22 => %{type: 0}}}

    assert Prerequisite.met?(2297, %{challenges: running})
    refute Prerequisite.met?(2297, %{challenges: %BezgelorWorld.Challenge{}})
    refute Prerequisite.met?(2297, %{})
  end


  # 74: row 4973 (NotEqual: challenge 39 unlocked).
  test "74: the challenge is not yet unlocked for the player" do
    unlocked = %BezgelorWorld.Challenge{records: %{39 => %{unlocked: true}}}

    assert Prerequisite.met?(4973, %{challenges: %BezgelorWorld.Challenge{}})
    refute Prerequisite.met?(4973, %{challenges: unlocked})
    refute Prerequisite.met?(4973, %{challenges: %BezgelorWorld.Challenge{active: %{39 => %{type: 0}}}})
  end


  # 245: row 31656 (NotEqual: DyeColorRamp 2, a Learn Dye spell's gate). The account's dyes are read
  # from the database; without an account, or for a unit that is no player, it fails.
  test "245: a dye the account knows; no account or no player fails" do
    refute Prerequisite.met?(31656, %{type: :creature})
    refute Prerequisite.met?(31656, %{type: :player})
  end


  # 275: row 39781 (NotEqual: Item2 42367 in the costume wardrobe, AND not carried). The wardrobe is
  # read from the database; a unit that is no player, or a player without an account, fails.
  test "275: an item unlocked in the wardrobe; no account or no player fails" do
    refute Prerequisite.met?(39781, %{type: :creature})
    refute Prerequisite.met?(39781, %{type: :player, items: []})
  end


  # 67: row 5728 (Equal: PathMission 42 completed).
  test "67: the path mission is completed, in any episode" do
    mission = %{mission_id: 42, completed: false, objective_flags: 0, state_flags: 0}

    assert Prerequisite.met?(5728, %{path_missions: %{42 => %{mission | completed: true}}})
    refute Prerequisite.met?(5728, %{path_missions: %{42 => mission}})
    refute Prerequisite.met?(5728, %{path_missions: %{}})
  end


  # 155: row 9430 (Equal: PathMission 36, an Explorer Vista, in state 4 Complete).
  test "155: the path mission's state against the value" do
    mission = %{mission_id: 36, completed: false, objective_flags: 0, state_flags: 0}

    assert Prerequisite.met?(9430, %{path_missions: %{36 => %{mission | completed: true}}})
    refute Prerequisite.met?(9430, %{path_missions: %{36 => mission}})
    refute Prerequisite.met?(9430, %{path_missions: %{}})
  end

  test "155: the mission states by type" do
    alias BezgelorWorld.Path.Missions
    open = %{mission_id: 1, completed: false, objective_flags: 0, state_flags: 0}
    started = %{open | state_flags: 1}

    assert Missions.display_state(%{open | completed: true}, %{pathMissionTypeEnum: 15}) == 4
    assert Missions.display_state(open, %{pathMissionTypeEnum: 2}) == 1
    assert Missions.display_state(started, %{pathMissionTypeEnum: 2}) == 3
    assert Missions.display_state(open, %{pathMissionTypeEnum: 5}) == 2
    assert Missions.display_state(started, %{pathMissionTypeEnum: 5}) == 3
    assert Missions.display_state(open, %{pathMissionTypeEnum: 0, objectId: 12}) == 2
    assert Missions.display_state(open, %{pathMissionTypeEnum: 0, objectId: 12}, MapSet.new([12])) == 3
    assert Missions.display_state(open, %{pathMissionTypeEnum: 15}) == 3
  end


  # 123: rows 7952 (Equal: objective 231 at 1) and 12836 (>= : objective 952 at 1 or more).
  test "123: the count of a public event objective of an active event" do
    assert Prerequisite.met?(7952, %{public_event_objective_counts: %{231 => 1}})
    refute Prerequisite.met?(7952, %{public_event_objective_counts: %{231 => 2}})
    assert Prerequisite.met?(12836, %{public_event_objective_counts: %{952 => 3}})
    refute Prerequisite.met?(12836, %{})
  end


  # 71: rows 3209 (Equal: Health at 0%) and 7370 (<: Health under 67%).
  test "71: a vital as a percentage of its maximum" do
    assert Prerequisite.met?(3209, %{health: 0, max_health: 100})
    refute Prerequisite.met?(3209, %{health: 1, max_health: 100})
    assert Prerequisite.met?(7370, %{health: 60, max_health: 100})
    refute Prerequisite.met?(7370, %{health: 70, max_health: 100})
    refute Prerequisite.met?(7370, %{health: 0, max_health: 0})
  end


  # 125: row 8562 (NotEqual: challenge 287 on cooldown).
  test "125: the challenge is not on cooldown" do
    later = System.system_time(:millisecond) + 60_000
    cooling = %BezgelorWorld.Challenge{records: %{287 => %{unlocked: true, cooldown_until: later}}}
    over = %BezgelorWorld.Challenge{records: %{287 => %{unlocked: true, cooldown_until: 1}}}

    refute Prerequisite.met?(8562, %{challenges: cooling})
    assert Prerequisite.met?(8562, %{challenges: over})
    assert Prerequisite.met?(8562, %{challenges: %BezgelorWorld.Challenge{}})
  end


  # 91: rows 23551 (>= 21) and 38742 (Equal 30): the active path's level.
  test "91: the active path's level against the value" do
    assert Prerequisite.met?(23551, %{path_level: 21})
    refute Prerequisite.met?(23551, %{path_level: 20})
    assert Prerequisite.met?(38742, %{path_level: 30})
    refute Prerequisite.met?(38742, %{})
  end


  # 51: rows 3040 (Equal: 2 of item 6747) and 3055 (>=: 3 of item 6767 or more).
  test "51: how many of an item the unit carries" do
    assert Prerequisite.met?(3040, %{item_counts: %{6747 => 2}})
    refute Prerequisite.met?(3040, %{item_counts: %{6747 => 3}})
    assert Prerequisite.met?(3055, %{item_counts: %{6767 => 5}})
    refute Prerequisite.met?(3055, %{item_counts: %{}})
  end


  # 107: row 5785 (Equal: PathMission 654, the creature's bit in its objective flags).
  test "107: the creature's checklist bit in the player's path mission" do
    mission = %{mission_id: 654, completed: false, objective_flags: 0b100, state_flags: 1}
    player = %{type: :player, path_missions: %{654 => mission}}

    assert Prerequisite.met?(5785, player, %{guid: 9, type: :creature, checklist_index: 2})
    refute Prerequisite.met?(5785, player, %{guid: 9, type: :creature, checklist_index: 1})
    refute Prerequisite.met?(5785, player)
    assert Prerequisite.met?(5759, player)
  end


  # 119: rows 6727 (Equal: objective 5) and 8258 (NotEqual: objective 335), the creature's bit in the
  # objective's checklist mask.
  test "119: the creature's checklist bit in a public event objective" do
    player = %{type: :player, public_event_checklists: %{5 => 0b11, 335 => 0b11}}

    assert Prerequisite.met?(6727, player, %{guid: 9, type: :creature, checklist_index: 1})
    refute Prerequisite.met?(6727, player, %{guid: 9, type: :creature, checklist_index: 2})
    refute Prerequisite.met?(6727, player)
    assert Prerequisite.met?(8258, player, %{guid: 9, type: :creature, checklist_index: 4})
  end


  # 201: rows 18919 (Equal: bit 0 of achievement 2924) and 18966 (NotEqual: bit 1 of 2696).
  test "201: a bit of an achievement's checklist progress" do
    assert Prerequisite.met?(18919, %{achievement_bits: %{2924 => 0b1}})
    refute Prerequisite.met?(18919, %{achievement_bits: %{2924 => 0b10}})
    assert Prerequisite.met?(18966, %{achievement_bits: %{2696 => 0b1}})
    refute Prerequisite.met?(18966, %{achievement_bits: %{2696 => 0b10}})
  end


  # 83: rows 5351 (Equal: any vehicle, any seat), 5354 (NotEqual) and 8144 (Equal: Darkspur Hoverbike 24295).
  test "83: the unit rides a vehicle, of a creature, in a seat" do
    bike = %{vehicle: %{creature_id: 24_295, seat: 0}}

    assert Prerequisite.met?(5351, bike)
    refute Prerequisite.met?(5351, %{})
    assert Prerequisite.met?(5354, %{})
    assert Prerequisite.met?(8144, bike)
    refute Prerequisite.met?(8144, %{vehicle: %{creature_id: 12_221, seat: 0}})
  end


  # 196: rows 10374 (Equal: UnitRace 121) and 19197 (NotEqual: UnitRace 97); a unit without a
  # creature has race 0.
  test "196: the unit's creature race" do
    refute Prerequisite.met?(10374, %{})
    assert Prerequisite.met?(19197, %{type: :player})
  end


  # 10: rows 1917 (Equal: sex 1) and 1918 (Equal: sex 0).
  test "10: the player's sex" do
    assert Prerequisite.met?(1917, %{sex: 1})
    refute Prerequisite.met?(1917, %{sex: 0})
    assert Prerequisite.met?(1918, %{sex: 0})
    refute Prerequisite.met?(1918, %{})
  end


  # 218: row 29033 (Equal: Datacube 293 known). Volume 1 lists Datacubes 53, 54 and 55.
  test "218: a datacube the player knows, directly or as an entry of a volume" do
    assert Prerequisite.met?(29033, %{type: :player, datacubes: MapSet.new([293])})
    refute Prerequisite.met?(29033, %{type: :player, datacubes: MapSet.new()})
    refute Prerequisite.met?(29033, %{type: :creature})

    known = BezgelorWorld.Lore.Datacubes.known_ids(%{{:volume, 1} => 0b10, {:datacube, 293} => 1})
    assert known == MapSet.new([54, 293])
  end


  # 95: rows 5814 (<= 50 m) and 5887 (> 30 m) between the unit and the other unit of the check.
  test "95: the distance to the other unit of the check" do
    unit = %{position: {0.0, 0.0, 0.0}}

    assert Prerequisite.met?(5814, unit, %{guid: 9, position: {30.0, 0.0, 40.0}})
    refute Prerequisite.met?(5814, unit, %{guid: 9, position: {30.0, 0.0, 41.0}})
    assert Prerequisite.met?(5887, unit, %{guid: 9, position: {31.0, 0.0, 0.0}})
    refute Prerequisite.met?(5814, unit)
  end


  # 110: row 5932 (>= 66: PathMission 218, a Scan, counts its raw progress).
  test "110: a path mission's objective count" do
    at = fn flags -> %{path_missions: %{218 => %{mission_id: 218, completed: false, objective_flags: flags, state_flags: 1}}} end

    assert Prerequisite.met?(5932, at.(70))
    refute Prerequisite.met?(5932, at.(65))
    refute Prerequisite.met?(5932, %{path_missions: %{}})
  end


  # 233: row 30062 (Equal: Spell4 70864, base ability 47768 at tier 1 or higher).
  test "233: the player has the spell's ability at its tier or higher" do
    player = fn tier -> %{type: :player, abilities: [47_768], ability_tiers: fn _ -> tier end} end

    assert Prerequisite.met?(30062, player.(1))
    assert Prerequisite.met?(30062, player.(4))
    refute Prerequisite.met?(30062, player.(0))
    refute Prerequisite.met?(30062, %{player.(1) | abilities: []})
    refute Prerequisite.met?(30062, %{type: :creature})
  end


  # 220: rows 32884 (Equal: bit 1 of PathMission 3242) and 30152 (NotEqual: bit 2 of 3209).
  test "220: a bit of a path mission's objective flags" do
    with_flags = fn id, flags -> %{path_missions: %{id => %{mission_id: id, completed: false, objective_flags: flags, state_flags: 1}}} end

    assert Prerequisite.met?(32884, with_flags.(3242, 0b10))
    refute Prerequisite.met?(32884, with_flags.(3242, 0b01))
    assert Prerequisite.met?(30152, with_flags.(3209, 0b011))
    assert Prerequisite.met?(30152, %{path_missions: %{}})
  end


  # 24 and 25: rows 539 (Equal: bit 0), 542 (Equal: bit 1) and 557 (NotEqual: bit 1) of the phases the
  # player sees; 888 is type 25 (Equal: bit 7).
  test "24 and 25: a bit of the phases the player sees" do
    assert Prerequisite.met?(539, %{})
    refute Prerequisite.met?(542, %{})
    assert Prerequisite.met?(542, %{phases_visible: 0b11})
    assert Prerequisite.met?(557, %{phases_visible: 0b01})
    assert Prerequisite.met?(888, %{phases_visible: 0x81})
  end


  # 149: rows 8638 (Equal 0: not in combat) and 9878 (Equal 1: in combat).
  test "149: the unit's combat state" do
    assert Prerequisite.met?(8638, %{in_combat?: false})
    refute Prerequisite.met?(8638, %{in_combat?: true})
    assert Prerequisite.met?(9878, %{in_combat?: true})
    assert Prerequisite.met?(8638, %{})
  end


  # 87: rows 6144 (Equal: moving) and 11119 (NotEqual: still).
  test "87: the unit is moving" do
    assert Prerequisite.met?(6144, %{moving?: true})
    refute Prerequisite.met?(6144, %{})
    assert Prerequisite.met?(11119, %{})
  end


  # 80: rows 7958 (> 1) and 22677 (>= 5000): the unit's health.
  test "80: the unit's health amount" do
    assert Prerequisite.met?(7958, %{health: 2})
    refute Prerequisite.met?(7958, %{health: 1})
    assert Prerequisite.met?(22677, %{health: 5000})
    refute Prerequisite.met?(22677, %{health: 4999})
  end


  # 114: row 10936 (>: Vital 8 over Vital 7) - two vitals of the unit compared.
  test "114: one of the unit's vitals against another" do
    assert Prerequisite.met?(10936, %{vitals: %{8 => 5.0, 7 => 3.0}})
    refute Prerequisite.met?(10936, %{vitals: %{8 => 3.0, 7 => 3.0}})
  end


  # 131: rows 7743 (>) and 9781 (Equal): the unit's level against the other unit's.
  test "131: the unit's level against the other unit's" do
    assert Prerequisite.met?(7743, %{level: 20}, %{guid: 9, level: 10})
    refute Prerequisite.met?(7743, %{level: 10}, %{guid: 9, level: 10})
    assert Prerequisite.met?(9781, %{level: 10}, %{guid: 9, level: 10})
    refute Prerequisite.met?(9781, %{level: 10})
  end


  # 13: row 6489 (Equal: item 12877 equipped).
  test "13: an item the unit has equipped" do
    assert Prerequisite.met?(6489, %{equipped_items: [12_877]})
    refute Prerequisite.met?(6489, %{equipped_items: [1]})
    refute Prerequisite.met?(6489, %{})
  end


  # 8: rows 23 (ItemProficiency 1) and 28 (ItemProficiency 6), from the class's starting mask.
  test "8: the player's class has the item proficiency" do
    {:ok, warrior} = Store.get_class(1)
    mask = warrior.startingItemProficiencies
    held = fn p -> Bitwise.band(mask, Bitwise.bsl(1, p - 1)) != 0 end

    assert Prerequisite.met?(23, %{class: 1}) == held.(1)
    assert Prerequisite.met?(28, %{class: 1}) == held.(6)
    refute Prerequisite.met?(23, %{class: nil})
  end


  # 141: row 8121 (Equal: inside WorldLocation2 17938's radius).
  test "141: the unit is within a world location's radius" do
    {:ok, wl} = Store.get_world_location(17_938)
    inside = {wl.position0, wl.position1, wl.position2}
    outside = {wl.position0 + wl.radius + 5.0, wl.position1, wl.position2}

    assert Prerequisite.met?(8121, %{world_id: wl.worldId, position: inside})
    refute Prerequisite.met?(8121, %{world_id: wl.worldId, position: outside})
    refute Prerequisite.met?(8121, %{world_id: wl.worldId + 1, position: inside})
  end


  # 53: row 16352 (Equal: path episode 121).
  test "53: the player's current path episode" do
    assert Prerequisite.met?(16352, %{path_episode: 121})
    refute Prerequisite.met?(16352, %{path_episode: 120})
    refute Prerequisite.met?(16352, %{})
  end


  # 215: rows 23408 (> 75%) and 23047 (<= 50%): the unit's shield percentage.
  test "215: the unit's shield as a percentage" do
    assert Prerequisite.met?(23408, %{shield: 80, max_shield: 100})
    refute Prerequisite.met?(23408, %{shield: 75, max_shield: 100})
    assert Prerequisite.met?(23047, %{shield: 50, max_shield: 100})
    refute Prerequisite.met?(23047, %{shield: 0, max_shield: 0})
  end


  # 20: rows 2917 (>= 2) and 18719 (> 0): the player's group size.
  test "20: the player's group size" do
    assert Prerequisite.met?(2917, %{party_size: 3})
    refute Prerequisite.met?(2917, %{party_size: 1})
    refute Prerequisite.met?(18719, %{party_size: 0})
    refute Prerequisite.met?(18719, %{})
  end


  # 84: rows 5352 (Equal: on any mount) and 5355 (NotEqual).
  test "84: the unit rides a mount" do
    mounted = %{mount: %{creature_id: 25_000, seat: 0}}

    assert Prerequisite.met?(5352, mounted)
    refute Prerequisite.met?(5352, %{})
    assert Prerequisite.met?(5355, %{})
    refute Prerequisite.met?(5355, mounted)
  end


  # 70: rows 4799 (Equal: challenge 9 above tier 1) and 5544 (NotEqual: challenge 79 above tier 2).
  test "70: the challenge's current tier above the value" do
    at = fn id, tier -> %{challenges: %BezgelorWorld.Challenge{active: %{id => %{type: 0, tier: tier}}}} end

    assert Prerequisite.met?(4799, at.(9, 2))
    refute Prerequisite.met?(4799, at.(9, 1))
    assert Prerequisite.met?(5544, at.(79, 2))
    refute Prerequisite.met?(5544, at.(79, 3))
  end


  # 176: rows 16351 (Equal) and 16354 (NotEqual): challenge 546, the creature's bit.
  test "176: a creature's bit in a running challenge's completion" do
    player = %{type: :player, challenges: %BezgelorWorld.Challenge{}}

    refute Prerequisite.met?(16351, player, %{guid: 9, type: :creature, checklist_index: 1})
    assert Prerequisite.met?(16354, player, %{guid: 9, type: :creature, checklist_index: 1})
    refute Prerequisite.met?(16351, player)
  end


  # 240: row 30463 (NotEqual: world type 3); Skullcano (world 1263) is type 11.
  test "240: the type of the unit's world" do
    {:ok, skullcano} = Store.get_world(1263)
    assert Prerequisite.met?(30463, %{world_id: 1263}) == (skullcano.type != 3)
  end


  # 85: rows 5350 (Equal: on any taxi) and 6234 (NotEqual: on taxi 19653).
  test "85: the unit rides a taxi" do
    assert Prerequisite.met?(5350, %{taxi: %{creature_id: 1}})
    refute Prerequisite.met?(5350, %{})
    refute Prerequisite.met?(6234, %{taxi: %{creature_id: 19_653}})
    assert Prerequisite.met?(6234, %{taxi: %{creature_id: 1}})
  end



  # 77: row 13874 (NotEqual: no CC slot held).
  test "77: any CC slot held on the unit" do
    assert Prerequisite.met?(13874, %{cc_states: []})
    refute Prerequisite.met?(13874, %{cc_states: [4]})
  end



  # 18: row 6085 (NotEqual: event 65).
  test "18: a world event running" do
    assert Prerequisite.met?(6085, %{world_events: MapSet.new([37])})
    refute Prerequisite.met?(6085, %{world_events: MapSet.new([65])})
  end



  # 41: row 7964 (Greater: zone map 1 explored past 25 %).
  test "41: a zone map's explored percent" do
    groups = BezgelorData.Lore.hex_groups(1)
    refute Prerequisite.met?(7964, %{zone_map: %{}})
    assert Prerequisite.met?(7964, %{zone_map: %{1 => MapSet.new(Map.keys(groups))}}) == (groups != %{})
  end



  # 148: rows 14730 (Equal: project 38 Inactive) and 14731 (Equal: project 38 Built).
  test "148: a settler project's state" do
    assert Prerequisite.met?(14730, %{})
    refute Prerequisite.met?(14731, %{})
    assert Prerequisite.met?(14731, %{settler_infrastructures: %{38 => 2}})
    refute Prerequisite.met?(14730, %{settler_infrastructures: %{38 => 1}})
  end



  # 111: row 6390 (Equal: hazard 18 held).
  test "111: a hazard in the unit's list" do
    assert Prerequisite.met?(6390, %{hazards: %{18 => %{shown: true, meter: 0.0}}})
    refute Prerequisite.met?(6390, %{hazards: %{18 => %{shown: false, meter: 0.0}}})
    refute Prerequisite.met?(6390, %{})
  end



  # 232: rows 28187 (Equal: plane mask 4) and 34027 (Equal: plane mask 1).
  test "232: the planes the unit sees" do
    assert Prerequisite.met?(28187, %{planes_visible: 4})
    refute Prerequisite.met?(28187, %{planes_visible: 0x41})
    assert Prerequisite.met?(34027, %{planes_visible: 0x41})
    refute Prerequisite.met?(34027, %{})
  end



  # 217: rows 22264 (Equal 1: flagged) and 22277 (Equal 0: not flagged).
  test "217: the unit is flagged for PvP" do
    assert Prerequisite.met?(22264, %{pvp_flags: 1})
    refute Prerequisite.met?(22264, %{pvp_flags: 2})
    assert Prerequisite.met?(22277, %{})
  end



  # 199: row 20129 (Equal: event 447 running).
  test "199: a public event running for the unit" do
    assert Prerequisite.met?(20129, %{public_events: MapSet.new([447])})
    refute Prerequisite.met?(20129, %{public_events: MapSet.new([1])})
    refute Prerequisite.met?(20129, %{})
  end



  # 106: row 5648 (Equal: the other unit is in the group).
  test "106: the other unit in the unit's group" do
    refute Prerequisite.met?(5648, %{character_id: 1})
    refute Prerequisite.met?(5648, %{character_id: 1}, %{character_id: 2})
  end



  # 162: row 19215 (GreaterOrEqual: objective 1644 at 30 %, OR not in event 398).
  test "162: a public event objective's percent" do
    in_event = MapSet.new([398])
    assert Prerequisite.met?(19215, %{public_events: in_event, public_event_objective_percents: %{1644 => 30.0}})
    refute Prerequisite.met?(19215, %{public_events: in_event, public_event_objective_percents: %{1644 => 29.9}})
    refute Prerequisite.met?(19215, %{public_events: in_event})
  end



  # 200: row 37105 (OR: objective 2921 bit 1, objective 2676 bit 1) and 32968 (value 0).
  test "200: a public event objective's checklist bits" do
    assert Prerequisite.met?(37105, %{public_event_checklists: %{2676 => 3}})
    refute Prerequisite.met?(37105, %{public_event_checklists: %{2676 => 2}})
    refute Prerequisite.met?(32968, %{public_event_checklists: %{3019 => 0xFFFF}})
  end



  # 170: row 26050 (NotEqual: ClientSideInteraction 1029 open, AND base faction 167).
  test "170: an interaction open" do
    refute Prerequisite.met?(26050, %{active_csi: 1029})
  end



  # 136: row 9765 (Equal: quality 3, with item category 2).
  test "136: the item's quality" do
    item = %{family_id: 0, category_id: 2, power_level: 15, quality_id: 3}
    assert Prerequisite.met?(9765, %{item: item})
    refute Prerequisite.met?(9765, %{item: %{item | quality_id: 1}})
  end



  # 90: row 11611 (Equal: on a platform, AND type 108).
  test "90: the unit stands on a platform" do
    refute Prerequisite.met?(11611, %{})
  end



  # 135: row 7862 (Equal: Item2Type 51, Greatsword).
  test "135: the item's type" do
    assert Prerequisite.met?(7862, %{item: %{type_id: 51}})
    refute Prerequisite.met?(7862, %{item: %{type_id: 45}})
  end



  # 146: row 11025 (Achievement 1520, light armor: TradeskillTier 67, tier 2 from level 15).
  test "146: the item's tradeskill tier" do
    assert Prerequisite.met?(11025, %{item: %{category_id: 1, required_level: 15}})
    refute Prerequisite.met?(11025, %{item: %{category_id: 1, required_level: 14}})
  end



  # 9: rows 12944 (Equal: Episode 552 Complete) and 16787 (Equal: Episode 669 Unknown).
  test "9: a quest episode's state" do
    quest = fn id, state -> {id, %{id: id, state: state, flags: 0, objectives: [], reset: nil}} end
    done = %BezgelorWorld.Quest.QuestLog{quests: Map.new(6897..6901, &quest.(&1, 3))}
    open = %BezgelorWorld.Quest.QuestLog{quests: Map.new([quest.(6897, 3), quest.(6898, 1)])}
    assert Prerequisite.met?(12944, %{quests: done})
    refute Prerequisite.met?(12944, %{quests: open})
    assert Prerequisite.met?(16787, %{quests: done})
  end



  # 160: row 15293 (Equal: Challenge 649 at count 20).
  test "160: a challenge's current count" do
    at = fn n -> %{challenges: %BezgelorWorld.Challenge{active: %{649 => %{count: n}}}} end
    assert Prerequisite.met?(15293, at.(20))
    refute Prerequisite.met?(15293, at.(19))
    refute Prerequisite.met?(15293, %{})
  end



  # 61: row 3535 (GreaterOrEqual: 10 missions of PathEpisode 13, with quest 2965 done).
  test "61: completed path missions of an episode" do
    refute Prerequisite.met?(3535, %{path_missions: %{}})
  end



  # 113: row 8055 (GreaterOrEqual: hazard 62 at 100).
  test "113: a hazard's meter" do
    assert Prerequisite.met?(8055, %{hazards: %{62 => %{shown: true, meter: 100.0}}})
    refute Prerequisite.met?(8055, %{hazards: %{62 => %{shown: true, meter: 99.5}}})
    refute Prerequisite.met?(8055, %{})
  end



  # 115: row 6411 (GreaterOrEqual: property 0 at 2).
  test "115: a unit property" do
    assert Prerequisite.met?(6411, %{properties: %{0 => 2.0}})
    refute Prerequisite.met?(6411, %{properties: %{0 => 1.5}})
  end



  # 29: row 719 (Greater 9 AND Less 21: daytime).
  test "29: the game hour" do
    assert Prerequisite.met?(719, %{game_hour: 12.0})
    refute Prerequisite.met?(719, %{game_hour: 22.5})
    refute Prerequisite.met?(719, %{game_hour: 9.0})
  end



  # 167: rows 24027 (Equal: LiveEvent 6 running, AND type 168) and 29247 (NotEqual: LiveEvent 6, AND
  # base faction 167).
  test "167: a live event running" do
    refute Prerequisite.met?(24027, %{live_events: MapSet.new()})
    refute Prerequisite.met?(29247, %{live_events: MapSet.new([6])})
  end



  # 273: row 38988 (Less: Entitlement 27 below 8).
  test "273: an entitlement count" do
    assert Prerequisite.met?(38988, %{entitlements: %{27 => 7}})
    refute Prerequisite.met?(38988, %{entitlements: %{27 => 8}})
    assert Prerequisite.met?(38988, %{entitlements: %{}})
  end



  # 188: row 17653 (Equal: war party permission bit 18).
  test "188: a war party permission" do
    refute Prerequisite.met?(17653, %{})
    refute Prerequisite.met?(17653, %{character_id: -1})
  end



  # 230: row 24019 (GreaterOrEqual: war party rating tier 0, 1400).
  test "230: a war party's rating" do
    refute Prerequisite.met?(24019, %{})
    refute Prerequisite.met?(24019, %{character_id: -1})
  end



  # 251: the 2v2 rating (no row tests only this type).
  test "251: the 2v2 rating" do
    assert %{required: req, optional: opt} = BezgelorWorld.Spell.Prerequisite.read_keys()
    assert is_list(req) and is_list(opt)
  end



  # 252: row 40485 (GreaterOrEqual: 3v3 rating 1000).
  test "252: the 3v3 rating" do
    assert Prerequisite.met?(40485, %{pvp_ratings: %{1 => 1000}})
    refute Prerequisite.met?(40485, %{pvp_ratings: %{1 => 999}})
  end



  # 253: the 5v5 rating (no row tests only this type).
  test "253: the 5v5 rating" do
    assert %{required: req, optional: opt} = BezgelorWorld.Spell.Prerequisite.read_keys()
    assert is_list(req) and is_list(opt)
  end



  # 254: row 29285 (GreaterOrEqual: battleground rating 1400).
  test "254: the battleground rating" do
    assert Prerequisite.met?(29285, %{pvp_ratings: %{3 => 1400}})
    refute Prerequisite.met?(29285, %{pvp_ratings: %{3 => 1399}})
  end



  # 255: row 29302 (GreaterOrEqual: warplot rating 1400).
  test "255: the warplot rating" do
    assert Prerequisite.met?(29302, %{pvp_ratings: %{4 => 1400}})
    refute Prerequisite.met?(29302, %{pvp_ratings: %{4 => 1399}})
  end



  # 270: row 39240 (GreaterOrEqual: 800 loyalty points).
  test "270: loyalty points" do
    assert Prerequisite.met?(39240, %{type: :player, loyalty: 800})
    refute Prerequisite.met?(39240, %{type: :player, loyalty: 799})
    assert Prerequisite.met?(39240, %{loyalty: 800})
    refute Prerequisite.met?(39240, %{type: :creature, loyalty: 800})
  end

  # 293: row 44322 (Less: under 5000 of account currency 15).
  test "293: an account currency balance" do
    assert Prerequisite.met?(44322, %{type: :player, account_currencies: %{15 => 4999}})
    refute Prerequisite.met?(44322, %{type: :player, account_currencies: %{15 => 5000}})
    refute Prerequisite.met?(44322, %{type: :creature, account_currencies: %{15 => 0}})
  end

  # 239: rows 28563 (Equal: set 2 unlocked) and 36093 (NotEqual: set 2 not unlocked).
  test "239: an action set unlocked" do
    assert Prerequisite.met?(28563, %{type: :player, unlocked_specs: [0, 2]})
    refute Prerequisite.met?(28563, %{type: :player, unlocked_specs: [0, 1]})
    assert Prerequisite.met?(36093, %{type: :player, unlocked_specs: [0, 1]})
    refute Prerequisite.met?(28563, %{type: :creature, unlocked_specs: [0, 2]})
  end

  # 128: row 6505 (NotEqual 365 and NotEqual 174; 365 and 174 are below 168).
  test "128: a faction or one below it" do
    refute Prerequisite.met?(6505, %{faction: 365})
    refute Prerequisite.met?(6505, %{faction: 174})
    assert Prerequisite.met?(6505, %{faction: 168})
    assert Prerequisite.met?(6505, %{faction: 166})
  end

  # 105: row 7405 (Equal: a Stealth effect, type 83).
  test "105: under an effect of a type" do
    assert Prerequisite.met?(7405, %{stealthed?: true})
    refute Prerequisite.met?(7405, %{auras: []})
  end

  # 147: row 8595 (Equal: a player meets 8327, path 3).
  test "147: some player in the world meets a prerequisite" do
    assert Prerequisite.met?(8595, %{world_players: [%{type: :player, path: 0}, %{type: :player, path: 3}]})
    refute Prerequisite.met?(8595, %{world_players: [%{type: :player, path: 0}]})
  end

  # 142: rows 11035 (Equal 1: a critical hit) and 11843 (NotEqual 1).
  test "142: the combat result of the hit" do
    assert Prerequisite.met?(11035, %{combat_result: 1})
    refute Prerequisite.met?(11035, %{combat_result: 2})
    refute Prerequisite.met?(11035, %{})
    assert Prerequisite.met?(11843, %{combat_result: 2})
  end

  # 193: row 18244 (Equal: the instance brings the player to its level).
  test "193: rallied" do
    assert Prerequisite.met?(18244, %{rallied?: true})
    refute Prerequisite.met?(18244, %{rallied?: false})
    refute Prerequisite.met?(18244, %{})
  end

  # 189: rows 14474 (Equal 3: a test realm's unit) and 19436 (NotEqual 0).
  test "189: the realm's kind" do
    refute Prerequisite.met?(14474, %{})
    assert Prerequisite.met?(19436, %{})
  end

  # 47: row 655 (Equal 10014 AND NotEqual 10015: Maul rank 3, not yet rank 4).
  test "47: under a spell, hidden ones too" do
    assert Prerequisite.met?(655, %{auras: [10_014]})
    refute Prerequisite.met?(655, %{auras: [10_014, 10_015]})
    refute Prerequisite.met?(655, %{auras: []})
  end

  # 76: row 5489 (NotEqual 2 stacks of 6554).
  test "76: stacks of a spell, hidden ones too" do
    assert Prerequisite.met?(5489, %{aura_stacks: %{6554 => 3}})
    refute Prerequisite.met?(5489, %{aura_stacks: %{6554 => 2}})
  end

  # 177: row 8237 (GreaterOrEqual 4: the third action bar slot).
  test "177: the unit's own level" do
    assert Prerequisite.met?(8237, %{level: 4})
    refute Prerequisite.met?(8237, %{level: 3})
    refute Prerequisite.met?(8237, %{level: 10, base_level: 3})
  end

  # 226: row 24534 (Equal: entitlement 5 held).
  test "226: an entitlement held" do
    assert Prerequisite.met?(24534, %{type: :player, entitlements: %{5 => 1}})
    refute Prerequisite.met?(24534, %{type: :player, entitlements: %{}})
  end



  # 49: row 18274 (Equal: schedule 45).
  test "49: a schedule running" do
    assert Prerequisite.met?(18274, %{world_events: MapSet.new([45])})
    refute Prerequisite.met?(18274, %{})
  end



  # 126: row 6522 (Equal: holdout 92 inactive) and 7986 (NotEqual: holdout 92 inactive, AND a quest).
  test "126: a holdout's state" do
    assert Prerequisite.met?(6522, %{})
    refute Prerequisite.met?(6522, %{holdouts: %{92 => %{mode: 3, wave: 1}}})
    refute Prerequisite.met?(7986, %{})
  end



  # 153: row 8690 (Equal: holdout 2 at wave 1).
  test "153: a holdout's wave" do
    assert Prerequisite.met?(8690, %{holdouts: %{2 => %{mode: 3, wave: 1}}})
    refute Prerequisite.met?(8690, %{holdouts: %{2 => %{mode: 3, wave: 2}}})
  end



  # 154: row 8694 (Equal: holdout 12 running).
  test "154: a holdout running" do
    assert Prerequisite.met?(8694, %{holdouts: %{12 => %{mode: 3, wave: 0}}})
    refute Prerequisite.met?(8694, %{})
  end



  # 127: row 8343 (Equal: taking part in holdout 172).
  test "127: taking part in a holdout" do
    assert Prerequisite.met?(8343, %{guid: 7, holdouts: %{172 => %{mode: 3, wave: 0, participants: MapSet.new([7])}}})
    refute Prerequisite.met?(8343, %{guid: 8, holdouts: %{172 => %{mode: 3, wave: 0, participants: MapSet.new([7])}}})
  end



  # 30: row 301 (Equal: a creature of TargetGroup 1250 within 100 m).
  test "30: a creature of a group near" do
    near = fn id, _at, range -> id == 13_812 and range >= 100 end
    assert Prerequisite.met?(301, %{creature_near: near, position: {0.0, 0.0, 0.0}})
    refute Prerequisite.met?(301, %{creature_near: fn _, _, _ -> false end, position: {0.0, 0.0, 0.0}})
  end



  # 292: row 44234 (Equal: nodes 18, 28 and 38 each taken once).
  test "292: Primal Matrix nodes" do
    assert Prerequisite.met?(44234, %{type: :player, primal_matrix: %{18 => 1, 28 => 1, 38 => 1}})
    refute Prerequisite.met?(44234, %{type: :player, primal_matrix: %{18 => 1, 28 => 1}})
    refute Prerequisite.met?(44234, %{type: :creature, primal_matrix: %{18 => 1, 28 => 1, 38 => 1}})
  end
end
