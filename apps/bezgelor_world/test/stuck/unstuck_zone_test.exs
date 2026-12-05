defmodule BezgelorWorld.Zone.UnstuckZoneTest do
  @moduledoc """
  The Stuck window's resurrect cast in a real zone instance (`ClientStuck` action 3, Spell4
  52577): it kills a calm player when the 10 s cast ends, and is refused in combat. Every
  packet the fake player receives is checked by the client oracle when it is available
  (`BezgelorWorld.ScriptCase`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Death
  alias BezgelorWorld.Zone.DeathHooks

  @free 52_577
  @paid 53_455
  @cast_ms 10_000
  @protogames_academy 3173

  setup do
    saved =
      for key <- [:death_penalty, :death_overrides],
          do: {key, Application.get_env(:bezgelor_world, key)}

    Application.put_env(:bezgelor_world, :death_penalty, :gentle)
    Application.put_env(:bezgelor_world, :death_overrides, %{countdown_ms: 0})

    on_exit(fn ->
      for {key, value} <- saved,
          do:
            if(value == nil,
              do: Application.delete_env(:bezgelor_world, key),
              else: Application.put_env(:bezgelor_world, key, value)
            )
    end)

    :ok
  end

  defp open_world,
    do: start_zone(world_id: 426, instance_id: 800_000 + System.unique_integer([:positive]))

  defp zone_pid({world_id, instance_id}),
    do: GenServer.whereis(Instance.via_tuple(world_id, instance_id))

  defp watch_deaths do
    test = self()
    id = "unstuck-zone-test-#{System.unique_integer([:positive])}"

    :telemetry.attach_many(
      id,
      [[:bezgelor, :death, :died], [:bezgelor, :death, :resurrected]],
      fn event, _measurements, meta, _ -> send(test, {:death_event, List.last(event), meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)
  end

  # The next death screen (ServerResurrectionShow with `dead` 1; client unpack 0x14008def0),
  # skipping the "alive" one a wake sends.
  defp death_screen do
    payload = await_packet(:server_resurrection_show)

    {[_ghost, cost, _countdown, dead, flags, _caster, _wake_here, force], _} =
      Enum.map_reduce([32, 32, 32, 1, 8, 1, 32, 32], PacketReader.new(payload), fn bits, r ->
        {:ok, v, r} = PacketReader.read_bits(r, bits)
        {v, r}
      end)

    if dead == 1, do: %{cost: cost, flags: flags, force_ms: force}, else: death_screen()
  end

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

  test "a calm player dies when the cast ends and gets a death screen with only the Holo-Crypt" do
    watch_deaths()
    zone = open_world()
    guid = enter(zone, connection(), position: {10.0, 0.0, 10.0})
    collect_packets(200)

    ask(zone, guid)
    Process.sleep(1_000)
    assert health(zone, guid) > 0
    refute_received {:death_event, :died, _}

    assert_receive {:death_event, :died, _}, @cast_ms + 4_000
    shown = death_screen()
    assert shown.flags == Death.flag(:holocrypt)
    assert shown.cost == 0
    assert shown.force_ms == 600_000

    # No wake by itself.
    refute_receive {:death_event, :resurrected, _}, 1_000
    assert health(zone, guid) == 0

    # Nothing that wakes it where it fell is accepted, and the screen comes back unchanged.
    for option <- [:wake_here, :wake_here_token] do
      Instance.resurrect(zone, guid, Death.flag(option))
      assert death_screen().flags == Death.flag(:holocrypt)
      assert health(zone, guid) == 0
    end

    # Nor does another player's resurrection.
    :sys.replace_state(zone_pid(zone), &DeathHooks.rez_request(&1, guid, guid + 1, 0.25))
    Instance.resurrect(zone, guid, Death.flag(:caster))
    assert death_screen().flags == Death.flag(:holocrypt)
    assert health(zone, guid) == 0

    Instance.resurrect(zone, guid, Death.flag(:holocrypt))
    assert_receive {:death_event, :resurrected, %{method: :holocrypt, forced: false}}, 2_000
    assert_receive {:teleport_to, %{source: :holocrypt}}, 2_000
    assert health(zone, guid) > 0

    # The next, ordinary death offers Wake Here again.
    collect_packets(200)
    assert {:ok, :killed} = Instance.death_admin(zone, guid, :kill)
    assert death_screen().flags == Death.flag(:wake_here) + Death.flag(:holocrypt)
  end

  test "the auto-release still wakes a player who presses nothing" do
    Application.put_env(:bezgelor_world, :death_overrides, %{countdown_ms: 0, force_rez_ms: 1_500})

    watch_deaths()
    zone = open_world()
    guid = enter(zone, connection(), position: {10.0, 0.0, 10.0})
    collect_packets(200)

    ask(zone, guid)
    assert_receive {:death_event, :died, _}, @cast_ms + 4_000
    refute_receive {:death_event, :resurrected, _}, 500
    assert_receive {:death_event, :resurrected, %{method: :holocrypt, forced: true}}, 3_000
  end

  test "in an instance: the Holo-Crypt and Exit Instance, no Wake Here even where the mode gives it everywhere" do
    Application.put_env(:bezgelor_world, :death_overrides, %{
      countdown_ms: 0,
      wake_here_everywhere: true
    })

    watch_deaths()

    zone =
      start_zone(
        world_id: @protogames_academy,
        instance_id: 800_000 + System.unique_integer([:positive]),
        instance: %{kind: :dungeon, difficulty: 0, owner: {:solo, 1}}
      )

    guid = enter(zone, connection(), position: {-24_400.0, -974.0, -28_977.0})
    collect_packets(300)

    ask(zone, guid)
    assert_receive {:death_event, :died, _}, @cast_ms + 4_000
    assert death_screen().flags == Death.flag(:holocrypt) + Death.flag(:exit_instance)

    Instance.resurrect(zone, guid, Death.flag(:wake_here))
    assert death_screen().flags == Death.flag(:holocrypt) + Death.flag(:exit_instance)
    assert health(zone, guid) == 0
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
