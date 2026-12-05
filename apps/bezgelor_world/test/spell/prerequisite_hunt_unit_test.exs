defmodule BezgelorWorld.Spell.PrerequisiteHuntUnitTest do
  @moduledoc """
  Spell prerequisite type 171 (the other unit is a clue of a started scavenger hunt), and the
  units the zone keeps for it from the clue lists it sends.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.Prerequisite
  alias BezgelorWorld.Zone.PathHooks

  @equal 1

  defp answer(unit, other) do
    {id, comparison} =
      Enum.find_value(Store.list(:prerequisites), fn entry ->
        Enum.find_value(0..2, fn i ->
          if Map.get(entry, :"prerequisiteTypeId#{i}") == 171,
            do: {entry.id, Map.get(entry, :"prerequisiteComparisonId#{i}")}
        end)
      end) || flunk("no row of type 171")

    {:ok, _flags, conditions} =
      Prerequisite.trace(id, Map.put(unit, :prerequisite_other, other))

    result = Enum.find_value(conditions, fn {{t, _, _, _}, r} -> if t == 171, do: {r} end) |> elem(0)
    if comparison == @equal, do: result, else: not result
  end

  test "the type is handled and read by the unit facts" do
    assert 171 in Prerequisite.handled_types()
    assert :hunt_units in Prerequisite.read_keys().optional
  end

  test "a unit sent as a clue holds, another does not" do
    unit = %{character_id: 1, hunt_units: MapSet.new([11, 12])}
    assert answer(unit, 11)
    refute answer(unit, 13)
    refute answer(%{character_id: 1}, 11)
  end

  test "the zone's units are those of every unsolved clue sent to the player" do
    state = %{path_hooks: %{hunt_units: %{1 => %{100 => [11], 101 => [12, 13]}}}}
    assert PathHooks.hunt_units(state, 1) == MapSet.new([11, 12, 13])
    assert PathHooks.hunt_units(state, 2) == MapSet.new()
  end
end
