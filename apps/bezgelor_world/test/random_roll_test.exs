defmodule BezgelorWorld.RandomRollTest do
  @moduledoc """
  Who is sent a `/roll`: the roller and every member of its group, wherever they are, and nobody
  else (the client shows a roll only of its own character or of a member of its group). Uses the
  application's Group.Manager and WorldManager.
  """
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorCore.EntityId
  alias BezgelorProtocol.Handler.RandomRollHandler
  alias BezgelorProtocol.PacketWriter
  alias BezgelorWorld.Group.Manager
  alias BezgelorWorld.WorldManager

  @roller 9_440_001
  @far_member 9_440_002
  @member 9_440_003
  @bystander 9_440_004
  @everyone [@roller, @far_member, @member, @bystander]
  # The far member is in another zone.
  @zones %{@roller => 426, @far_member => 51, @member => 426, @bystander => 426}

  setup do
    test = self()

    for cid <- @everyone do
      connection = spawn_link(fn -> connection(test, cid) end)
      :ok = WorldManager.register_session(cid, cid, "Roller#{cid}", connection)
      :ok = WorldManager.update_session_zone(cid, @zones[cid], 1)
      Manager.player_online(cid, member(cid, connection))
    end

    on_exit(fn ->
      group = Manager.group_id(@roller)

      for cid <- @everyone do
        if group, do: Manager.leave_group(cid, group)
        Manager.player_offline(cid)
        WorldManager.unregister_session(cid)
      end

      Manager.sync()
    end)

    :ok
  end

  defp member(cid, connection) do
    %{
      name: "Roller#{cid}",
      faction: 167,
      race: 1,
      class: 1,
      sex: 0,
      level: 3,
      path: 0,
      guid: EntityId.player(cid),
      connection: connection,
      world_id: @zones[cid],
      world_zone_id: 647,
      instance_id: 1,
      position: {0.0, 0.0, 0.0},
      health: 600,
      health_max: 600
    }
  end

  # A fake connection: reports the roll results it is sent.
  defp connection(test, cid) do
    receive do
      {:"$gen_cast", {:send_packet, :server_random_roll_response, data}} ->
        send(test, {:roll, cid, data})

      _ ->
        :ok
    end

    connection(test, cid)
  end

  defp roll(min, max) do
    payload =
      PacketWriter.new()
      |> PacketWriter.write_bits(0, 14)
      |> PacketWriter.write_bits(0, 64)
      |> PacketWriter.write_uint32_bits(min)
      |> PacketWriter.write_uint32_bits(max)
      |> PacketWriter.write_uint32_bits(0)
      |> PacketWriter.to_binary()

    state = %{
      session_data: %{
        entity_guid: EntityId.player(@roller),
        character: %{id: @roller},
        world_id: @zones[@roller],
        instance_id: 1
      }
    }

    assert {:ok, ^state} = RandomRollHandler.handle(payload, state)
  end

  # The results sent, as `{character_id, payload}`.
  defp sent(acc \\ []) do
    receive do
      {:roll, cid, data} -> sent([{cid, data} | acc])
    after
      200 -> Enum.sort(acc)
    end
  end

  defp decode(<<value::little-176>>) do
    import Bitwise
    field = fn from, bits -> value >>> from &&& (1 <<< bits) - 1 end
    {field.(0, 14), field.(14, 64), field.(78, 32), field.(110, 32), field.(142, 32)}
  end

  test "a player with no group is the only one sent the roll" do
    roll(5, 5)

    assert [{@roller, data}] = sent()
    assert decode(data) == {BezgelorCore.Realm.id(), @roller, 5, 5, 5}
  end

  test "every group member is sent the same roll, in another zone too; a bystander is not" do
    {:ok, _} = Manager.form_group([@roller, @far_member, @member], @roller)

    roll(1, 100)

    assert [{@roller, data}, {@far_member, data}, {@member, data}] = sent()
    assert {_, @roller, 1, 100, result} = decode(data)
    assert result in 1..100
  end

  test "a refused range sends nothing" do
    {:ok, _} = Manager.form_group([@roller, @member], @roller)

    roll(6, 1)
    roll(1, 2_000_000)

    assert sent() == []
  end
end
