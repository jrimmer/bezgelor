defmodule BezgelorWorld.Spell.SapVitalTest do
  @moduledoc """
  SapVital (Spell4EffectType 30): a share of a vital's maximum given or taken. Spell4 410
  "Level-Up" carries two: Health (vital 1) and Endurance (vital 5), each 100 % given.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{Caster, PlayerProperties}

  @level_up 410

  defp player do
    %{
      guid: 0x2000_0001,
      type: :player,
      entity_type: 20,
      position: {100.0, 0.0, 100.0},
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 166,
      level: 6,
      health: 300,
      max_health: 600,
      shield: 0,
      max_shield: 0,
      properties: PlayerProperties.base(3, 6),
      alive?: true,
      class: 3,
      vitals: %{},
      abilities: [],
      action_set: [],
      auras: []
    }
  end

  defp world(units) do
    counter = :counters.new(1, [])

    %{
      units_near: fn _position, _radius -> units end,
      unit: fn guid -> Enum.find(units, &(&1.guid == guid)) end,
      random: fn _a, b -> b end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }
  end

  test "Level-Up gives back all of the health and the endurance" do
    unit = player()
    request = %{spell4_id: @level_up, target_id: unit.guid, user_initiated: false}
    {c, actions} = Caster.cast(Caster.new(), request, unit, 0)

    actions =
      case for({:schedule, _, _} = a <- actions, do: a) do
        [{:schedule, delay, id}] -> actions ++ elem(Caster.execute(c, id, unit, delay, world([unit])), 1)
        [] -> actions
      end

    saps = for {:sap_vital, guid, vital, share} <- actions, do: {guid, vital, share}
    assert Enum.sort(saps) == [{unit.guid, 1, 1.0}, {unit.guid, 5, 1.0}]
  end
end
