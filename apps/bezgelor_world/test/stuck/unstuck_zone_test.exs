defmodule BezgelorWorld.Zone.UnstuckZoneTest do
  @moduledoc """
  The Stuck window's resurrect cast in a real zone instance (`ClientStuck` action 3, Spell4
  52577): it kills a calm player when the 10 s cast ends, and is refused in combat. Every
  packet the fake player receives is checked by the client oracle when it is available
  (`BezgelorWorld.ScriptCase`).
  """
  use BezgelorWorld.ScriptCase, async: false

  @free 52_577
  @paid 53_455
  @cast_ms 10_000

  defp ask(zone, guid, cast_id \\ 1) do
    Instance.cast_spell(zone, guid, %{
      spell4_id: @free,
      on_cooldown_spell4_id: @paid,
      tier: 1,
      target_id: 0,
      client_cast_id: cast_id
    })
  end

  defp health(zone, guid) do
    {:ok, entity} = Instance.get_entity(zone, guid)
    entity.health
  end

  test "a calm player dies when the cast ends, not before, and wakes at a Holo-Crypt at once" do
    test = self()

    :telemetry.attach_many(
      "unstuck-zone-test",
      [[:bezgelor, :death, :died], [:bezgelor, :death, :resurrected]],
      fn event, _measurements, meta, _ -> send(test, {:death_event, List.last(event), meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach("unstuck-zone-test") end)

    zone = start_zone(world_id: 426, instance_id: 800_000 + System.unique_integer([:positive]))
    guid = enter(zone, connection(), position: {10.0, 0.0, 10.0})
    collect_packets(200)

    ask(zone, guid)
    Process.sleep(1_000)
    assert health(zone, guid) > 0
    refute_received {:death_event, :died, _}

    assert_receive {:death_event, :died, _}, @cast_ms + 4_000
    assert_receive {:death_event, :resurrected, %{method: :holocrypt, forced: true}}, 2_000
    assert eventually(fn -> health(zone, guid) > 0 end, 2_000)
  end

  test "the Stuck window's choice (ClientStuck action 3) starts the free unstuck cast" do
    {world_id, instance_id} =
      zone = start_zone(world_id: 426, instance_id: 800_000 + System.unique_integer([:positive]))

    guid = enter(zone, connection(), position: {10.0, 0.0, 10.0})
    collect_packets(200)

    payload =
      BezgelorProtocol.PacketWriter.new()
      |> BezgelorProtocol.PacketWriter.write_bits(3, 3)
      |> BezgelorProtocol.PacketWriter.write_bits(7, 32)
      |> BezgelorProtocol.PacketWriter.flush_bits()
      |> BezgelorProtocol.PacketWriter.to_binary()

    state = %BezgelorProtocol.Connection{
      connection_type: :world,
      session_data: %{
        in_world: true,
        entity_guid: guid,
        world_id: world_id,
        instance_id: instance_id,
        character_name: "Scripted"
      }
    }

    assert {:ok, _} = BezgelorWorld.Handler.StuckHandler.handle(payload, state)

    zone_pid = GenServer.whereis(Instance.via_tuple(world_id, instance_id))

    assert eventually(
             fn ->
               %{caster: caster} = :sys.get_state(zone_pid).player_info[guid]
               BezgelorWorld.Zone.UnstuckHooks.pending(caster) != []
             end,
             2_000
           )

    assert Instance.stuck_cancel(zone, guid) == :none
  end

  test "in combat it is refused with a chat line, and nothing dies" do
    zone = start_zone(world_id: 426, instance_id: 800_000 + System.unique_integer([:positive]))
    guid = enter(zone, connection(), position: {10.0, 0.0, 10.0})
    {:ok, creature} = Instance.spawn_creature(zone, 1, {12.0, 0.0, 10.0})
    damage(zone, creature, guid, 10)
    collect_packets(300)

    ask(zone, guid)
    assert await_packet(:server_chat) != nil
    Process.sleep(@cast_ms + 1_500)
    assert health(zone, guid) > 0
  end
end
