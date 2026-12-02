defmodule BezgelorWorld.Zone.ElderootTreeTest do
  @moduledoc """
  Player reports on "Everything You Ever Wanted to Know" (8784, Everstar Grove): the quest is
  taken from Elderoot and nothing happens; Elderoot is there twice.

  Elderoot (Creature2 36247) is drawn with the whole tree, PRP_Tree_Elderoot_000 (Creature2DisplayInfo
  27745, hit radius 75). Its designed spawn stood at the quest's marker (WorldLocation2 40355), a point
  41 m above the ground and 28 m from the trunk of the map's own Elderoot, the prop 1616496
  (Cine_EverstarGrove_ElderrootAwakened_EXPORT_elderoot), so the client drew a second tree in the air
  beside the one players see. The tree on the ground is a prop, which cannot be selected, so talking to
  it did nothing; the objective (15740, ActivateEntity, TargetGroup 7580 = 36247) counts
  talking to the unit (`Quest.ObjectiveRules`, an interaction). `BezgelorWorld.PropBindings` now binds
  the unit to the prop and moves it onto it (`prop_bindings.json`, `tools/research/npe/prop_bindings.py`):
  one tree, the one the player talks to.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Quest.MemoryStore

  @elderoot 36_247
  @quest 8784
  @prop 1_616_496
  @prop_at {-338.654, -909.635, -3263.055}

  setup do
    id = 72_900 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone = start_zone(world_id: 990, instance_id: 852_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  test "Elderoot stands on the map's Elderoot, bound to it, and is there once", %{zone: zone} do
    assert [elderoot] = creatures_of(zone, @elderoot, @prop_at, 120.0)
    {x, y, z} = elderoot.entity.position
    assert_in_delta x, elem(@prop_at, 0), 0.05
    assert_in_delta y, elem(@prop_at, 1), 0.05
    assert_in_delta z, elem(@prop_at, 2), 0.05
    assert ServerEntityCreate.from_creature(elderoot).active_prop_id == @prop
  end

  test "talking to Elderoot is listening to him", %{id: id, zone: zone} do
    [elderoot] = creatures_of(zone, @elderoot, @prop_at, 120.0)
    # On the ground of Elderoot Refuge, below his face.
    guid =
      enter(zone, connection(),
        id: id,
        position: {-370.0, -909.0, -3262.0},
        character: [level: 4, faction_id: 166]
      )

    {:ok, _} = Instance.quest_command(zone, guid, {:add, @quest})
    assert state(id) == 1

    Instance.entity_interact(zone, guid, elderoot.entity.guid)

    assert eventually(fn -> state(id) == 2 end, 3_000),
           "8784 after talking to Elderoot: #{inspect(MemoryStore.dump(id) |> get_in([:quests, @quest]))}"
  end

  defp state(id), do: (MemoryStore.dump(id) |> get_in([:quests, @quest]) || %{})[:state]
end
