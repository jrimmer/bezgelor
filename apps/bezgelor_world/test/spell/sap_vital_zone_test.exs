defmodule BezgelorWorld.Spell.SapVitalZoneTest do
  @moduledoc """
  The zone's side of SapVital: a share of maximum health given or taken. A level-up casts the
  "Level-Up" spell (docs/design/designed-values.md; the cast is tested in quest/zone_quest_test.exs).
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  setup do
    world_id = 970_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Sap"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)
    {:ok, zone: {world_id, 1}}
  end

  test "Spell4 410 cast on a hurt player gives its health back", %{zone: zone} do
    guid = enter_player(zone, 1, health: 1_000)

    :sys.replace_state(Instance.via_tuple(elem(zone, 0), 1), fn state ->
      update_in(state.entities[guid], &%{&1 | health: 300})
    end)

    cast(zone, guid, {:spell4, 410}, guid)

    eventually(fn -> player(zone, guid).health == player(zone, guid).max_health end)
  end
end
