defmodule BezgelorWorld.Spell.PrerequisiteHousingDuelPetTest do
  @moduledoc """
  Spell prerequisite types 204 (dueling), 266 (pet) and 182 / 186 / 260 (the
  residence the other unit belongs to), on the client's own rows.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.Prerequisite

  @equal 1
  @not_equal 2

  # What the condition of `type` in a client row evaluates to for `unit` asking about `other`,
  # as met?/3 hands it on; the row's own comparison, undone when it is NotEqual.
  defp answer(type, unit, other) do
    {id, comparison} =
      Enum.find_value(Store.list(:prerequisites), fn entry ->
        Enum.find_value(0..2, fn i ->
          if Map.get(entry, :"prerequisiteTypeId#{i}") == type,
            do: {entry.id, Map.get(entry, :"prerequisiteComparisonId#{i}")}
        end)
      end) || flunk("no row of type #{type}")

    unit = if other, do: Map.put(unit, :prerequisite_other_unit, other), else: unit
    {:ok, _flags, conditions} = Prerequisite.trace(id, unit)
    result = Enum.find_value(conditions, fn {{t, _, _, _}, result} -> if t == type, do: {result} end) |> elem(0)

    case comparison do
      @equal -> result
      @not_equal -> not result
    end
  end

  defp check(type, unit, other, expected), do: assert(answer(type, unit, other) == expected, "type #{type}")

  test "the types are handled" do
    for type <- [182, 186, 204, 241, 260, 266], do: assert(type in Prerequisite.handled_types())
  end

  test "204: a player in a duel; 266: a pet" do
    check(204, %{character_id: 1, dueling?: true}, nil, true)
    check(204, %{character_id: 1}, nil, false)
    check(266, %{entity_type: 24}, nil, true)
    check(266, %{entity_type: 20}, nil, false)
  end

  test "182 / 260: the owner of the other unit's residence; 186: its neighbour" do
    home = %{id: 7, owner_id: 1, neighbours: %{2 => %{}}}
    plug = %{residence_id: 7}
    owner = %{character_id: 1, zone_residence: home}
    friend = %{character_id: 2, zone_residence: home}

    for type <- [182, 260] do
      check(type, owner, plug, true)
      check(type, friend, plug, false)
    end

    check(186, friend, plug, true)
    check(186, owner, plug, false)

    # Another residence, or no other unit: the condition does not hold.
    for type <- [182, 186, 260], other <- [%{residence_id: 8}, nil] do
      assert {:ok, _, conditions} =
               type
               |> row_id()
               |> Prerequisite.trace(if(other, do: Map.put(owner, :prerequisite_other_unit, other), else: owner))

      assert Enum.all?(conditions, fn {{t, _, _, _}, result} -> t != type or result == false end)
    end
  end

  defp row_id(type) do
    Enum.find_value(Store.list(:prerequisites), fn entry ->
      if Enum.any?(0..2, &(Map.get(entry, :"prerequisiteTypeId#{&1}") == type)), do: entry.id
    end)
  end
end
