defmodule BezgelorWorld.Zone.VirtualItemLootTest do
  @moduledoc """
  "So, Ye Wanna Be a Pirate" (10587): using the Deadstar Clothesline drops the Marauder Pantaloons
  (VirtualItem 1227) as a loot pinata for the player, and looting it completes the step
  (`BezgelorWorld.Zone.Loot.virtual_dropped/4`, `ObjectiveRules.looted?/1`; designed from recordings of
  the retail quest, docs/design/designed-values.md, Quests).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  @world 51
  @quest 10_587
  @clothesline 75_495
  @pantaloons 1227

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    zone = start_zone(world_id: @world, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  defp save(id, objectives),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 0,
        objectives: objectives,
        reset: nil
      })

  defp quest(id), do: id |> MemoryStore.dump() |> get_in([:quests, @quest])

  defp drops({world, instance}),
    do: Instance.loot_list(GenServer.whereis(Instance.via_tuple(world, instance))).drops

  defp virtual_drops(zone), do: Enum.filter(drops(zone), &(&1.drop.kind == :virtual))

  test "the Clothesline drops the Pantaloons; looting them completes the step", %{
    id: id,
    zone: zone
  } do
    save(id, [0, 0, 0, 0, 0, 0])

    assert [%{entity: %{guid: unit, position: at}} | _] =
             creatures_of(zone, @clothesline, {0.0, 0.0, 0.0}, 100_000.0)

    guid =
      enter(zone, connection(), id: id, position: at, character: [level: 10], health: 10_000)

    collect_packets(200)

    Instance.activate_unit(zone, guid, unit)

    assert eventually(fn -> virtual_drops(zone) != [] end, 5_000),
           "no drop: #{inspect(drops(zone))}"

    [drop] = virtual_drops(zone)
    assert drop.drop.item_id == @pantaloons
    assert drop.members == [guid]
    # The use itself counted for nothing.
    assert quest(id).objectives == [0, 0, 0, 0, 0, 0]

    # A second use while the Pantaloons wait drops nothing more.
    Instance.activate_unit(zone, guid, unit)
    collect_packets(2_500)
    assert length(virtual_drops(zone)) == 1

    Instance.loot(zone, guid, {:loot_item, drop.id})

    assert eventually(fn -> match?(%{objectives: [1 | _]}, quest(id)) end, 3_000),
           "21444 not credited: #{inspect(quest(id))}"

    assert virtual_drops(zone) == []
  end
end
