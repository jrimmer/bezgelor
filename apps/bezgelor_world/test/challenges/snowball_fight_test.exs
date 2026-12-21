defmodule BezgelorWorld.Challenges.SnowballFightTest do
  @moduledoc """
  GitHub #2750: "Snow's Fall: Snowball Fight" (challenge 286, Wigwalli Playgrounds, Whitevale), "Hit Lopp
  children with snowballs before time runs out". Its spell 31138 is aimed at the ground (25 m, a 5 m
  circle: Spell4Telegraph 7453, TelegraphDamage 3958). In a retail recording each throw counted the
  children it hit, one or two, and not the throw (docs/design/designed-values.md).
  """
  use BezgelorWorld.ScriptCase, async: false

  @snowball_fight 286
  @snowball 31_138
  # The reward pane's units (TargetGroup 2694), and the Snow Pile, which is not one.
  @lopp_child 25_364
  @other_lopp_child 25_369
  @snow_pile 25_366

  @moduletag timeout: 120_000

  # Spawns the units from the client's creature tables (`Instance.spawn_creature/3` knows test templates only).
  defmodule Spawner do
    @moduledoc false
    use BezgelorWorld.Script

    @impl true
    def on_signal(:spawn, {creature_id, position}, _ctx), do: [{:spawn, creature_id, position, tag: :spawned}]
    def on_signal(_name, _data, _ctx), do: :ok
  end

  test "a snowball counts each Lopp child in its circle, and none outside it" do
    zone = start_zone(scripts: [{:map, :all, Spawner, nil}])

    guid =
      enter(zone, connection(),
        id: 79_000 + System.unique_integer([:positive]),
        position: {0.0, 0.0, 0.0},
        character: [level: 27]
      )

    spawn_unit(zone, @lopp_child, {15.0, 0.0, 0.0})
    spawn_unit(zone, @other_lopp_child, {16.0, 0.0, 1.0})
    spawn_unit(zone, @snow_pile, {15.0, 0.0, 1.0})
    spawn_unit(zone, @lopp_child, {-15.0, 0.0, 0.0})

    assert activity(zone, {:challenge, guid, :unlock, @snowball_fight, 1}) == :ok
    assert activity(zone, {:challenge, guid, :activate, @snowball_fight, 1}) == :ok
    assert count(zone, guid) == 0

    throw_at(zone, guid, {15.0, 0.0, 0.0})

    assert eventually(fn -> count(zone, guid) == 2 end, 3_000),
           "a throw at two children counted #{count(zone, guid)}"

    # It stays at two: nothing else of the throw counts.
    collect_packets(500)
    assert count(zone, guid) == 2
  end

  defp spawn_unit(zone, creature_id, position) do
    before = length(creatures_of(zone, creature_id, position, 0.5))
    :ok = trigger(zone, "Spawner", :on_signal, [:spawn, {creature_id, position}])
    assert length(creatures_of(zone, creature_id, position, 0.5)) == before + 1
  end

  defp throw_at(zone, guid, point) do
    Instance.cast_objective_ability(zone, guid, %{
      spell4_id: @snowball,
      target_id: 0,
      client_cast_id: 7,
      ground_position: point
    })
  end

  defp count(zone, guid),
    do: activity(zone, {:player_challenges, guid}).challenges.active[@snowball_fight].count
end
