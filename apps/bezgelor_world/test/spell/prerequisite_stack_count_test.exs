defmodule BezgelorWorld.Spell.PrerequisiteStackCountTest do
  @moduledoc """
  Prerequisite type 60, read as 59: the unit's stack count of the aura Spell4 `objectId`.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{PlayerProperties, Prerequisite}

  @pos {100.0, 0.0, 100.0}
  @yaw 1.5
  @warrior 1

  defp player(level, extra) do
    Map.merge(
      %{
        guid: 0x2000_0001,
        type: :player,
        entity_type: 20,
        class: @warrior,
        race: 1,
        sex: 0,
        position: @pos,
        rotation: {@yaw, 0.0, 0.0},
        hit_radius: 1.0,
        faction: 166,
        level: level,
        health: 1_000,
        max_health: 5_000,
        shield: 0,
        max_shield: 0,
        properties: PlayerProperties.base(@warrior, level) |> Map.put(35, 300.0),
        alive?: true,
        vitals: %{},
        auras: [],
        abilities: [],
        action_set: []
      },
      extra
    )
  end

  test "type 60 compares an aura's stack count (7667: < 2, 7668: = 2 of Spell4 29994)" do
      two = player(24, %{aura_stacks: %{29994 => 2}})
      one = player(24, %{aura_stacks: %{29994 => 1}})
      assert Prerequisite.met?(7668, two)
      refute Prerequisite.met?(7667, two)
      assert Prerequisite.met?(7667, one)
    end
end
