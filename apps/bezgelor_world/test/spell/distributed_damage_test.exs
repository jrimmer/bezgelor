defmodule BezgelorWorld.Spell.DistributedDamageTest do
  @moduledoc """
  DistributedDamage: the units a row hits share its damage (Warrior Rive).
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.Telegraph
  alias BezgelorWorld.Spell.{Caster, PlayerProperties}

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

  defp creature(n, position) do
    %{
      guid: 0x4000_0000 + n,
      type: :creature,
      entity_type: 0,
      position: position,
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 171,
      level: 24,
      health: 1_000_000,
      max_health: 1_000_000,
      shield: 0,
      max_shield: 0,
      properties: %{},
      alive?: true
    }
  end

  defp ahead(distance, degrees_left \\ 0),
    do:
      Telegraph.point_for_telegraph(
        @pos,
        @yaw + :math.pi() / 2 + degrees_left * :math.pi() / 180,
        distance
      )

  defp world(units) do
    counter = :counters.new(1, [])

    %{
      units_near: fn _position, _radius -> units end,
      unit: fn guid -> Enum.find(units, &(&1.guid == guid)) end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 9_999
        low, _high -> low
      end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }
  end

  defp flat(actions),
    do:
      Enum.flat_map(actions, fn
        {:impact, _, _, landed, _} -> landed
        a -> [a]
      end)

  describe "DistributedDamage (Warrior Rive, 88012)" do
    defp rive(mobs) do
      me = player(24, %{})
      {c, actions} = Caster.cast(Caster.new(), %{spell4_id: 88012}, me, 0)
      [{at, id}] = for {:schedule, at, id} <- actions, do: {at, id}
      {_c, actions} = Caster.execute(c, id, me, at, world([me | mobs]))
      for {:damage, guid, n, _source} <- flat(actions), do: {guid, n}
    end

    test "the units it hits share its damage" do
      [{_, alone}] = rive([creature(1, ahead(2.0))])
      assert alone > 0

      shared = rive([creature(1, ahead(2.0)), creature(2, ahead(2.0, 10))])
      assert length(shared) == 2
      for {_, n} <- shared, do: assert(abs(n - alone / 2) <= 1)
    end
  end
end
