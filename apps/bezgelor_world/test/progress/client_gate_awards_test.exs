defmodule BezgelorWorld.Progress.ClientGateAwardsTest do
  @moduledoc """
  Every unit a quest names must be usable: its client gate must be able to pass.

  The client adds no activation (no quest-giver, talk, interact or spell entry, so no cursor and no
  ClientActivateUnit) to a unit whose Creature2 `prerequisiteIdAnimState` fails (WildStar64.exe
  0x14046c4d0 sets the unit's state word +0x1900 to 1 and 0x140479560 returns before adding any
  activation), and checks `prerequisiteIdActivateSpell0N` before casting the unit's activate spell.
  The Crimson Isle Ship Controls (39962) shipped unusable that way: their gate 10053 is "achievement
  1730 == 1", a scripted achievement (type 12) nothing on the server awarded.

  This test walks every unit a quest names (giver, receiver, the objective's unit or TargetGroup,
  the objective's `targetGroupIdRewardPane`) and evaluates each gate three-valued: a condition is
  the set of values it can take. An achievement condition (type 7, 0x14049f770: completion 1 or 0
  compared with `value`) can be either only when the server can award the achievement
  (`BezgelorData.AchievementTypes.implemented?/1` or `BezgelorWorld.Progress.ScriptedAwards`);
  otherwise its completion is always 0. Every other condition type can be either (no claim about
  auras, paths or quest state). A gate that can never be true fails the test, unless the unit is
  in `@known` with its reason.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.{AchievementTypes, Store}
  alias BezgelorWorld.Progress.ScriptedAwards

  # Units whose gate cannot pass and that no quest step needs, each checked against the client
  # tables. None of these is named by a Quest2 objective, giver or receiver today, so the walk
  # above does not reach them; they are listed so the known cases are written down, and the second
  # test fails if one of them becomes passable. A new entry needs the same check: the unit is
  # optional content or dead in retail too. Never add a unit a quest step needs; award its
  # achievement in ScriptedAwards instead.
  @known %{
    # Eldan Security Panel, Everstar Grove (Blighted Tunnel), Scientist path puzzle: gate 28979 is
    # Scientist AND 5269 != 1 AND 5282 == 1. 5282 "Door Control Panel - Scientist Puzzle" is type
    # 12 (scripted) and how retail awarded it (a scanbot scan is likely) is not evidenced. Optional
    # path content: no quest names them.
    52_888 => "Scientist puzzle panel, Everstar Grove: needs scripted 5282 (optional)",
    52_889 => "Scientist puzzle panel, Everstar Grove: needs scripted 5282 (optional)",
    52_890 => "Scientist puzzle panel, Everstar Grove: needs scripted 5282 (optional)",
    # Exo-Lab Security Panel, Levian Bay (Star-Comm Station), Scientist path puzzle: gate 23126 is
    # Scientist AND 4243 == 1 AND 4244 != 1. 4243 "Fix the Spark" is type 12 (scripted), not
    # evidenced. Optional, as above.
    52_784 => "Scientist puzzle panel, Levian Bay: needs scripted 4243 (optional)",
    52_785 => "Scientist puzzle panel, Levian Bay: needs scripted 4243 (optional)",
    52_786 => "Scientist puzzle panel, Levian Bay: needs scripted 4243 (optional)",
    # Map - Illium - Messhall: its AnimState prerequisite 2221 is not in Prerequisite.tbl, so the
    # client's own lookup fails too: dead in retail.
    40_561 => "prerequisite 2221 absent from Prerequisite.tbl (dead in retail)"
  }

  @objective_creature_types [3, 5, 9, 12, 21]
  @objective_target_group_types [14, 18, 23]

  @equal 1
  @not_equal 2

  test "every quest unit's client gate can pass" do
    awardable = awardable_fun(MapSet.new(ScriptedAwards.achievement_ids()))
    units = quest_units()
    assert map_size(units) > 1000, "quest units not loaded (#{map_size(units)})"

    failing =
      for {creature_id, quests} <- units,
          not Map.has_key?(@known, creature_id),
          {gate, prerequisite_id} <- gates(creature_id),
          not MapSet.member?(possible(prerequisite_id, awardable), true),
          do: {creature_id, gate, prerequisite_id, quests |> Enum.sort() |> Enum.take(5)}

    assert failing == [],
           "quest units the client will never let a player use (gate cannot pass):\n" <>
             Enum.map_join(Enum.sort(failing), "\n", fn {c, gate, p, quests} ->
               "  Creature2 #{c} #{name(c)}: #{gate} #{p}, quests #{inspect(quests)}, " <>
                 "achievements nothing awards: #{inspect(unawardable(p, awardable))}"
             end)
  end

  test "every known exception is still a unit whose gate cannot pass" do
    awardable = awardable_fun(MapSet.new(ScriptedAwards.achievement_ids()))

    for {creature_id, reason} <- @known do
      assert Enum.any?(gates(creature_id), fn {_gate, p} ->
               not MapSet.member?(possible(p, awardable), true)
             end),
             "#{creature_id} (#{reason}) can pass now: remove it from @known"
    end
  end

  describe "the evaluator itself" do
    test "10053 (1730 == 1, the Ship Controls) cannot pass when 1730 is not awarded" do
      assert MapSet.member?(possible(10053, fn id -> id == 1730 end), true)
      refute MapSet.member?(possible(10053, fn _ -> false end), true)
    end

    test "23127 (4243 != 1) passes while it is not completed, even if nothing awards it" do
      assert MapSet.member?(possible(23127, fn _ -> false end), true)
    end

    test "19791 (3178 == 0 AND BaseFaction) passes without 3178" do
      assert MapSet.member?(possible(19791, fn _ -> false end), true)
    end

    test "a missing prerequisite row never passes" do
      refute MapSet.member?(possible(2221, fn _ -> true end), true)
    end
  end

  # Is achievement `id` something the server can award?
  defp awardable_fun(scripted) do
    fn id ->
      MapSet.member?(scripted, id) or
        case Store.get_achievement(id) do
          {:ok, %{achievementTypeId: type}} -> AchievementTypes.implemented?(type)
          _ -> false
        end
    end
  end

  # %{creature_id => MapSet of quest ids that name it}
  defp quest_units do
    named =
      for quest <- Store.list(:quests),
          key <- [
            :objective0,
            :objective01,
            :objective02,
            :objective03,
            :objective04,
            :objective05
          ],
          objective_id = Map.get(quest, key) || 0,
          objective_id != 0,
          {:ok, objective} <- [Store.get_quest_objective(objective_id)],
          creature_id <- objective_creatures(objective),
          creature_id != 0,
          do: {creature_id, row_id(quest)}

    givers =
      for creature <- Store.list(:creatures_full),
          i <- 0..24,
          key <- [:"questIdGiven#{pad(i)}", :"questIdReceive#{pad(i)}"],
          quest_id = Map.get(creature, key) || 0,
          quest_id != 0,
          do: {row_id(creature), quest_id}

    Enum.reduce(named ++ givers, %{}, fn {c, q}, acc ->
      Map.update(acc, c, MapSet.new([q]), &MapSet.put(&1, q))
    end)
  end

  defp pad(i), do: String.pad_leading(Integer.to_string(i), 2, "0")

  defp row_id(row), do: Map.get(row, :ID) || Map.get(row, :id)

  defp objective_creatures(%{type: type, data: data} = objective) do
    direct =
      cond do
        type in @objective_creature_types -> [data]
        type in @objective_target_group_types -> group_creatures(data, MapSet.new())
        true -> []
      end

    direct ++ group_creatures(Map.get(objective, :targetGroupIdRewardPane) || 0, MapSet.new())
  end

  # TargetGroup types 1 and 2 list Creature2 ids in data0..data6; type 10 lists other groups.
  defp group_creatures(0, _seen), do: []

  defp group_creatures(id, seen) do
    if MapSet.member?(seen, id) do
      []
    else
      case Store.get_target_group(id) do
        {:ok, %{type: type} = group} when type in [1, 2] ->
          group_data(group)

        {:ok, %{type: 10} = group} ->
          Enum.flat_map(group_data(group), &group_creatures(&1, MapSet.put(seen, id)))

        _ ->
          []
      end
    end
  end

  defp group_data(group), do: for(i <- 0..6, v = Map.get(group, :"data#{i}") || 0, v != 0, do: v)

  # The unit's client gates: AnimState, and ActivateSpell0N where it has an activate spell.
  defp gates(creature_id) do
    case Store.get_creature_full(creature_id) do
      {:ok, creature} ->
        anim = [{:anim_state, Map.get(creature, :prerequisiteIdAnimState) || 0}]

        activate =
          for i <- 0..3,
              (Map.get(creature, :"spell4IdActivate0#{i}") || 0) != 0,
              do:
                {:"activate_spell_0#{i}",
                 Map.get(creature, :"prerequisiteIdActivateSpell0#{i}") || 0}

        Enum.reject(anim ++ activate, fn {_gate, p} -> p == 0 end)

      _ ->
        []
    end
  end

  # The set of values prerequisite `id` can take (as the client evaluates it: slots 0..2, stop at
  # the first type 0; flags bit 0 clear AND, set OR; a missing row is false).
  defp possible(id, awardable, depth \\ 0)
  defp possible(_id, _awardable, depth) when depth > 6, do: MapSet.new([true, false])

  defp possible(id, awardable, depth) do
    case Store.get_prerequisite(id) do
      {:ok, entry} ->
        values =
          0..2
          |> Enum.map(&condition(entry, &1))
          |> Enum.take_while(&(elem(&1, 0) != 0))
          |> Enum.map(&condition_values(&1, awardable, depth))

        combine(values, Bitwise.band(Map.get(entry, :flags, 0), 1))

      :error ->
        MapSet.new([false])
    end
  end

  defp condition(entry, i) do
    {Map.get(entry, :"prerequisiteTypeId#{i}", 0),
     Map.get(entry, :"prerequisiteComparisonId#{i}", 0), Map.get(entry, :"objectId#{i}", 0),
     Map.get(entry, :"value#{i}", 0)}
  end

  # AND (0): true needs every condition able to be true, false any able to be false; OR (1) the dual.
  defp combine(values, flag) do
    can = fn value -> &MapSet.member?(&1, value) end

    {can_true, can_false} =
      if flag == 0,
        do: {Enum.all?(values, can.(true)), Enum.any?(values, can.(false))},
        else: {Enum.any?(values, can.(true)), Enum.all?(values, can.(false))}

    MapSet.new(for {value, ok} <- [{true, can_true}, {false, can_false}], ok, do: value)
  end

  defp condition_values({7, comparison, achievement_id, value}, awardable, _depth) do
    done = if awardable.(achievement_id), do: [0, 1], else: [0]

    MapSet.new(done, fn d ->
      case comparison do
        @equal -> d == value
        @not_equal -> d != value
        _ -> false
      end
    end)
  end

  defp condition_values({11, comparison, other, _value}, awardable, depth) do
    inner = possible(other, awardable, depth + 1)
    if comparison == @not_equal, do: MapSet.new(inner, &(not &1)), else: inner
  end

  defp condition_values(_condition, _awardable, _depth), do: MapSet.new([true, false])

  defp unawardable(id, awardable, depth \\ 0)
  defp unawardable(_id, _awardable, depth) when depth > 6, do: []

  defp unawardable(id, awardable, depth) do
    case Store.get_prerequisite(id) do
      {:ok, entry} ->
        Enum.flat_map(0..2, fn i ->
          case condition(entry, i) do
            {7, _c, a, _v} -> if awardable.(a), do: [], else: [a]
            {11, _c, other, _v} -> unawardable(other, awardable, depth + 1)
            _ -> []
          end
        end)

      :error ->
        [{:missing_prerequisite, id}]
    end
  end

  defp name(creature_id) do
    case Store.get_creature_full(creature_id) do
      {:ok, c} -> inspect(BezgelorData.text_or_nil(Map.get(c, :localizedTextIdName) || 0))
      _ -> "?"
    end
  end
end
