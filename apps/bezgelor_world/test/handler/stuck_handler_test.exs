defmodule BezgelorWorld.Handler.StuckHandlerTest do
  @moduledoc """
  ClientStuck from the client's Stuck window (/stuck). Its third choice, `RecallDeath` (action 3,
  the "free suicide" unstuck), is answered by the `/c stuck` wait in the zone
  (`BezgelorWorld.Stuck.Chat`): the same start, the same refusals and the same System chat
  lines. Player reports 142 and 233: the choice did nothing.
  """
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorProtocol.{Connection, PacketReader, PacketWriter}
  alias BezgelorWorld.Handler.StuckHandler
  alias BezgelorWorld.Stuck.Cooldowns
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @here {100.0, 10.0, 100.0}

  setup do
    previous = Application.get_env(:bezgelor_world, :stuck)
    Application.put_env(:bezgelor_world, :stuck, wait_ms: 5_000)
    on_exit(fn -> Application.put_env(:bezgelor_world, :stuck, previous || []) end)

    world_id = 975_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)

    character_id = 710_000 + System.unique_integer([:positive])
    Cooldowns.clear(character_id)
    guid = EntityId.player(character_id)

    player = %Entity{
      guid: guid,
      type: :player,
      name: "Stuck",
      level: 6,
      position: @here,
      rotation: {0.0, 0.0, 0.0},
      health: 600,
      max_health: 600
    }

    character = %{
      id: character_id,
      name: "Stuck",
      class: 1,
      race: 1,
      level: 6,
      total_xp: 0,
      faction_id: 167,
      active_path: 0,
      world_id: world_id,
      world_zone_id: 0,
      title: 0
    }

    :ok = Instance.enter({world_id, 1}, player, character, self())

    # The connection's state as the handler sees it. No character id: there is no bind point
    # to look up (`Recall.destination/1`), so no database is needed.
    state = %Connection{
      connection_type: :world,
      session_data: %{
        in_world: true,
        entity_guid: guid,
        world_id: world_id,
        instance_id: 1,
        character_name: "Stuck"
      }
    }

    {:ok, zone: {world_id, 1}, guid: guid, state: state}
  end

  defp client_stuck(action, cast_id) do
    PacketWriter.new()
    |> PacketWriter.write_bits(action, 3)
    |> PacketWriter.write_bits(cast_id, 32)
    |> PacketWriter.flush_bits()
    |> PacketWriter.to_binary()
  end

  # The handler's reply: the opcodes sent and the text of every System chat line.
  defp reply(state, action, cast_id) do
    case StuckHandler.handle(client_stuck(action, cast_id), state) do
      {:reply_multi_world_encrypted, packets, _state} ->
        {Enum.map(packets, &elem(&1, 0)),
         for({:server_chat, payload} <- packets, do: chat_text(payload))}

      {:ok, _state} ->
        {[], []}
    end
  end

  defp chat_text(payload) do
    {:ok, _channel, r} = PacketReader.read_bits(PacketReader.new(payload), 14)
    {:ok, _id, r} = PacketReader.read_bits(r, 64)
    {:ok, _flags, r} = PacketReader.read_bits(r, 3)
    {:ok, _realm, r} = PacketReader.read_bits(r, 14)
    {:ok, _from, r} = PacketReader.read_bits(r, 64)
    {:ok, _name, r} = PacketReader.read_wide_string(r)
    {:ok, _from_realm, r} = PacketReader.read_wide_string(r)
    {:ok, _presence, r} = PacketReader.read_bits(r, 3)
    {:ok, text, _r} = PacketReader.read_wide_string(r)
    text
  end

  defp zone_pid({world_id, instance_id}),
    do: GenServer.whereis(Instance.via_tuple(world_id, instance_id))

  test "action 3 (RecallDeath) starts the /c stuck wait and says so in System chat", ctx do
    {opcodes, lines} = reply(ctx.state, 3, 41)

    # Only chat: the server does not cast the client's spell (52577), so no cast result either.
    assert opcodes == [:server_chat, :server_chat]
    assert Enum.any?(lines, &(&1 =~ "Hold still for 5 seconds")), inspect(lines)

    # The wait is the zone's: a second request is told it is already running.
    assert {:error, :already_waiting} = Instance.stuck_start(ctx.zone, ctx.guid, %{bind: nil})
    assert Instance.stuck_cancel(ctx.zone, ctx.guid) == :cancelled
  end

  test "action 3 while dead is refused with the /c stuck line, and no wait starts", ctx do
    guid = ctx.guid

    :sys.replace_state(zone_pid(ctx.zone), fn s ->
      put_in(s.player_info[guid].ghost, %{guid: 1})
    end)

    {_opcodes, lines} = reply(ctx.state, 3, 42)
    assert lines == ["You cannot use /c stuck while dead. Wake up first."]
    assert Instance.stuck_cancel(ctx.zone, ctx.guid) == :none
  end

  test "action 3 in combat is refused with the /c stuck line, and no wait starts", ctx do
    guid = ctx.guid

    :sys.replace_state(zone_pid(ctx.zone), fn s ->
      %{s | players_in_combat: MapSet.put(s.players_in_combat, guid)}
    end)

    {_opcodes, lines} = reply(ctx.state, 3, 43)
    assert lines == ["You cannot use /c stuck in combat."]
    assert Instance.stuck_cancel(ctx.zone, ctx.guid) == :none
  end
end
