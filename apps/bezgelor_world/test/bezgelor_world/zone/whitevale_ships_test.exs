defmodule BezgelorWorld.Zone.WhitevaleShipsTest do
  @moduledoc """
  The capital ships to Whitevale. Their InstancePortal rows name no world and their activate spells are
  Activate only, so the landing is the server's: `transport_ships.json` (#631) gives Illium's ship
  (Creature2 67494) WorldLocation2 32543 and Thayd's (67490) WorldLocation2 37803. This replaces the 1.1.2
  exit units of `objective_teleports.json`, which landed both in Prosperity Junction. The click goes through
  the instance portal: one move, to the table's landing.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Teleport
  alias BezgelorWorld.{Instances, ObjectiveTeleports}
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  setup do
    id = 71_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    {:ok, id: id}
  end

  defp unit(zone, creature_id, near) do
    assert [creature | _] = creatures_of(zone, creature_id, near, 30.0)
    creature.entity.guid
  end

  # The click: the activate spell is a yes/no prompt, answered yes as the client's window would; the zone then
  # hands the unit to the connection's instance portal.
  defp click(world, creature_id, at, %{id: id}) do
    zone = start_zone(world_id: world, instance_id: 810_000 + System.unique_integer([:positive]))
    guid = enter(zone, connection(), id: id, position: at, character: [level: 30], health: 10_000)
    collect_packets(200)
    ship = unit(zone, creature_id, at)

    Instance.activate_unit(zone, guid, ship, :cast, 1)

    receive do
      {:sent, :server_spell_start, <<cast_id::little-32, _::binary>>, _} ->
        Instance.client_side_interaction(zone, guid, cast_id, 3)
        Instance.client_side_interaction(zone, guid, cast_id, 1)
    after
      2_000 -> flunk("no spell start")
    end

    assert_receive {:connection_message, {:use_portal, ^ship}}, 8_000
    # The 1.1.2 exit unit no longer moves the player as well.
    refute_receive {:teleport_to, _}, 500
  end

  for {name, world, creature, at, location_id} <- [
        {"Illium", 22, 67_494, {-3464.3, -885.0, -559.5}, 32_543},
        {"Thayd", 51, 67_490, {4039.0, -803.2, -2311.0}, 37_803}
      ] do
    test "#{name}'s ship to Whitevale lands on WorldLocation2 #{location_id}", ctx do
      assert ObjectiveTeleports.exit_unit(unquote(creature), nil) == nil
      assert {:ok, location} = Teleport.world_location(unquote(location_id))
      assert location.world_id == 51

      assert {:ok, %{direction: :travel, to: ^location}} = Instances.portal(unquote(creature))
      click(unquote(world), unquote(creature), unquote(Macro.escape(at)), ctx)
    end
  end
end
