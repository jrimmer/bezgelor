defmodule BezgelorWorld.Zone.CreatureTableArmorTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.CreatureProperties
  alias BezgelorWorld.Zone.Creatures

  # Creature2 44940 Lumbering Hulker (difficulty 6): its spawns were captured with
  # interrupt armor 2 (stat 21).
  @hulker 44940
  # Creature2 4064: difficulty 0, a world object; the bare table default would give 1.
  @no_difficulty 4064

  defp armor(spawn_def),
    do: Enum.find_value(spawn_def[:stat_overrides] || [], &(&1.stat_id == 21 && &1.value))

  test "a spawn without a capture gets the table armor" do
    spawn_def =
      Creatures.with_table_armor(%{stat_overrides: [%{stat_id: 10, value: 38.0}]}, @hulker, 38)

    assert armor(spawn_def) == 2.0
  end

  test "a captured value is kept" do
    spawn_def = %{stat_overrides: [%{stat_id: 21, value: 0.0}]}
    assert Creatures.with_table_armor(spawn_def, @hulker, 38) == spawn_def
  end

  test "no armor for a creature without a difficulty" do
    assert Creatures.with_table_armor(%{}, @no_difficulty, 10) == %{}
  end

  # The formula against the retail captures (NexusForever world database, final live
  # era): 48,189 of 48,270 captured spawns match.
  @tag timeout: 120_000
  test "the table armor matches the retail captures" do
    path = Application.app_dir(:bezgelor_data, "priv/data/creature_spawns.json")

    rows =
      for z <- Jason.decode!(File.read!(path))["zone_spawns"],
          s <- z["creature_spawns"],
          st = s["stat_overrides"],
          is_list(st),
          %{"value" => captured} <- [Enum.find(st, &(&1["stat_id"] == 21))] do
        level = Enum.find_value(st, 1, &(&1["stat_id"] == 10 && trunc(&1["value"])))
        trunc(captured) == trunc(CreatureProperties.property(s["creature_id"], level, 44))
      end

    assert length(rows) > 40_000
    assert Enum.count(rows, & &1) / length(rows) > 0.995
  end
end
