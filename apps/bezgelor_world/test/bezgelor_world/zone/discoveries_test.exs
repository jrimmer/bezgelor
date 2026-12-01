defmodule BezgelorWorld.Zone.DiscoveriesTest do
  @moduledoc """
  Production report 12 (bez-wb66): "Interacting with a discovery does nothing". Uncovering a
  discovery indicator now turns up a chest with the player's loot (`BezgelorWorld.Zone.Discoveries`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.{Discoveries, Instance}

  # The Tier 2 indicator (Creature2 11255) of Northern Wilds 3.6 m from where report 12 was filed.
  @indicator {4421.6, -740.1295, -5468.103}
  @beside {4420.3, -740.7, -5471.4}
  @tier2 11_255
  @explorer 3
  @soldier 0

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    zone = start_zone(world_id: 426, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  defp chests(zone), do: creatures_of(zone, Discoveries.chest(), @indicator, 1.0)

  defp uncover(zone, guid) do
    assert [%{entity: %{guid: unit}} | _] = creatures_of(zone, @tier2, @indicator, 1.0)
    Instance.activate_unit(zone, guid, unit)
    unit
  end

  test "uncovering a discovery turns up a chest at it, with the player's loot and an Explorer's path XP",
       %{id: id, zone: zone} do
    guid =
      enter(zone, connection(),
        id: id,
        position: @beside,
        character: [level: 5, active_path: @explorer],
        health: 10_000
      )

    collect_packets(200)

    uncover(zone, guid)

    # The uncovering is a 2 s cast.
    assert eventually(fn -> chests(zone) != [] end, 5_000)
    ops = for {op, _} <- collect_packets(1_000), do: op
    # The loot at the chest (as a creature's is dropped) and the Explorer's path XP.
    assert :server_loot_notify in ops
    assert :server_path_update_xp in ops
  end

  test "a player uncovers an indicator once", %{id: id, zone: zone} do
    guid =
      enter(zone, connection(),
        id: id,
        position: @beside,
        character: [level: 5, active_path: @soldier],
        health: 10_000
      )

    collect_packets(200)

    unit = uncover(zone, guid)
    assert eventually(fn -> chests(zone) != [] end, 5_000)
    collect_packets(500)

    # Again, if the indicator is still there: no second chest.
    if creatures_of(zone, @tier2, @indicator, 1.0) != [],
      do: Instance.activate_unit(zone, guid, unit)

    collect_packets(3_000)
    assert length(chests(zone)) == 1
  end

  test "the chest's loot profile and the designed values" do
    assert Discoveries.tier(11_254) == 1 and Discoveries.tier(11_257) == 4 and
             Discoveries.tier(1) == nil

    assert BezgelorWorld.Loot.Profile.lootable?(Discoveries.profile(1, 5))
    assert Discoveries.profile(1, 5).rank == :challenger
    assert Discoveries.profile(2, 5).rank == :superior
    assert Discoveries.chest_ms() == 120_000
    assert Discoveries.path_xp(2) == 200
    assert Discoveries.roll(2, 10, 1) |> Enum.any?(&(&1.kind == :cash))
  end
end
