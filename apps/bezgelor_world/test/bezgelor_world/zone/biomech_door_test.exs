defmodule BezgelorWorld.Zone.BiomechDoorTest do
  @moduledoc """
  Player reports 650 and 651 ("Deciphering the Unknown", 6878): with Calidor's escort done and the five
  Strange Panels used, "Enter the Recombination Complex" (objective 12604, EnterZone 406) waited at the
  "Ellevar Teleporter" pad at the excavation, and stepping onto it did nothing. Both players stood beside
  the pad with objectives [1, 0, 5] (production, 2026-12-02). The pad must carry the player down to the pad
  inside the Bio-Mech AH47 Complex (zone 406's exit marker 25081, zone 1696), where the step is credited on
  arrival. The pads of `eldan_teleporters.json` are wired through `Zone.TeleporterHooks.moved/3`.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  # The step's map marker (WorldLocation2 25080), on top of the Ellevar Teleporter pad (Creature2 32630).
  @pad {-2911.335, -748.029, -2483.319}
  # Where Gar Gar stood when filing report 651, beside the pad, outside its trigger.
  @beside {-2914.7, -748.0, -2485.6}
  # A step further back, the way the escort ends (Calidor's last spline point is 21 units west).
  @approach {-2925.0, -748.0, -2488.0}
  # Zone 406's exit marker (WorldLocation2 25081), on the pad inside the complex.
  @inside {-2937.68, -854.635, -2620.262}

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    # The state both reporters were in: escort done, Enter the Recombination Complex open, checklist 5/5.
    MemoryStore.save_quest(id, %{id: 6878, state: 1, flags: 2, objectives: [1, 0, 5], reset: nil})

    zone = start_zone(world_id: 22, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  test "stepping onto the Ellevar Teleporter at the excavation carries the player into the complex",
       %{
         id: id,
         zone: zone
       } do
    guid =
      enter(zone, connection(),
        id: id,
        position: @approach,
        character: [level: 9],
        health: 10_000
      )

    collect_packets(200)

    Instance.player_moved(zone, guid, @beside, nil)
    _ = Instance.info(zone)
    refute_received {:teleport_to, _}

    Instance.player_moved(zone, guid, @pad, nil)

    assert_receive {:teleport_to, location}, 3_000

    assert location.position == @inside,
           "carried to #{inspect(location.position)} instead of the pad inside the complex"
  end
end
