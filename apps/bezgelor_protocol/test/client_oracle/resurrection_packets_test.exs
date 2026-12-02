defmodule BezgelorProtocol.ClientOracle.ResurrectionPacketsTest do
  @moduledoc "Player death and resurrection packets, checked against the client's parser."
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.{ClientOracle, PacketReader, PacketWriter}

  alias BezgelorProtocol.Packets.World.{
    ClientResurrectAccept,
    ServerEntityCreate,
    ServerEntityDeathState,
    ServerResurrectRequest,
    ServerResurrectionShow,
    ServerResurrectionState,
    ServerResurrectionUpdate,
    ServerStoryTextCommunicator
  }

  defp cut(payload), do: binary_part(payload, 0, byte_size(payload) - 1)

  test "ServerResurrectionShow with Wake Here options" do
    payload =
      ClientOracle.encode(ServerResurrectionShow, %ServerResurrectionShow{
        ghost_id: 0x6000_0001,
        rez_cost: 0,
        dead: true,
        show_rez_flags: 0x41
      })

    assert :ok = ClientOracle.accepts?(:server_resurrection_show, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_resurrection_show, cut(payload))
  end

  test "ServerResurrectionShow with the countdown, cost, cooldown and auto-release (the death flow)" do
    payload =
      ClientOracle.encode(ServerResurrectionShow, %ServerResurrectionShow{
        ghost_id: 0x6000_0001,
        rez_cost: 30,
        time_until_rez_ms: 5_000,
        dead: true,
        show_rez_flags: 0x43,
        has_caster_rez_request: true,
        time_until_wake_here_ms: 120_000,
        time_until_force_rez_ms: 600_000
      })

    assert {:ok, %{consumed_bits: 170}} = ClientOracle.unpack(:server_resurrection_show, payload)
    assert :ok = ClientOracle.accepts?(:server_resurrection_show, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_resurrection_show, cut(payload))
  end

  test "ServerResurrectionShow with dead 0 (the wake: the client hands control back to the body)" do
    payload =
      ClientOracle.encode(ServerResurrectionShow, %ServerResurrectionShow{ghost_id: 0, rez_cost: 0, dead: false, show_rez_flags: 0})

    assert {:ok, %{consumed_bits: 170}} = ClientOracle.unpack(:server_resurrection_show, payload)
    assert :ok = ClientOracle.accepts?(:server_resurrection_show, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_resurrection_show, cut(payload))
  end

  test "ServerResurrectionUpdate is 9 bits (client unpack 0x14008dfd0)" do
    payload =
      ClientOracle.encode(ServerResurrectionUpdate, %ServerResurrectionUpdate{show_rez_flags: 0x07, has_caster_rez_request: true})

    assert byte_size(payload) == 2
    assert {:ok, %{consumed_bits: 9}} = ClientOracle.unpack(:server_resurrection_update, payload)
    assert :ok = ClientOracle.accepts?(:server_resurrection_update, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_resurrection_update, cut(payload))
  end

  test "ServerResurrectRequest: caster, spell (18 bits), timer, fractions, position, flag" do
    payload =
      ClientOracle.encode(ServerResurrectRequest, %ServerResurrectRequest{
        unit_id: 0x2000_0002,
        spell_id: 30_330,
        health_fraction: 0.25,
        position: {61.8, -848.5, -500.3}
      })

    assert {:ok, %{consumed_bits: 243}} = ClientOracle.unpack(:server_resurrect_request, payload)
    assert :ok = ClientOracle.accepts?(:server_resurrect_request, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_resurrect_request, cut(payload))
  end

  test "ServerStoryTextCommunicator: a text line with a portrait, no token actors" do
    payload =
      ClientOracle.encode(ServerStoryTextCommunicator, %ServerStoryTextCommunicator{
        text_id: 656_103,
        creature_id: 65_788,
        duration_ms: 8_000,
        portrait_placement: 1,
        overlay: 2,
        background: 3
      })

    assert {:ok, %{consumed_bits: 129}} = ClientOracle.unpack(:server_story_text_communicator, payload)
    assert :ok = ClientOracle.accepts?(:server_story_text_communicator, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_story_text_communicator, cut(payload))
  end

  # NexusForever writes RezType with the 64-bit default; the client reads 8 bits.
  test "ServerResurrectionState is 9 bits" do
    payload =
      ClientOracle.encode(ServerResurrectionState, %ServerResurrectionState{rez_type: 0x04})

    assert byte_size(payload) == 2
    assert {:ok, %{consumed_bits: 9}} = ClientOracle.unpack(:server_resurrection_state, payload)
    assert :ok = ClientOracle.accepts?(:server_resurrection_state, payload)
  end

  test "a dead player's ghost (ServerEntityCreate, entity type 23)" do
    player = %ServerEntityCreate{
      guid: 0x2000_0001,
      entity_type: 20,
      character_id: 1,
      name: "Tester",
      race: 1,
      class: 1,
      bones: [0.1, -0.2, 0.0],
      stats: [{0, 0, 500}, {10, 0, 3}, {15, 0, 1}],
      properties: [{7, 500.0, 500.0}],
      visible_items: [{24, 5, 0, 0}, {25, 135, 0, 0}],
      faction1: 167,
      faction2: 167,
      position: {61.8, -848.5, -500.3},
      rotation: {-2.75, 0.0, 0.0}
    }

    ghost = ServerEntityCreate.ghost(player, 0x6000_0002, {62.0, -848.5, -500.0}, {-2.75, 0.0, 0.0})
    assert ghost.entity_type == 23
    assert {10, 0, 3} in ghost.stats
    payload = ClientOracle.encode(ServerEntityCreate, ghost)

    assert :ok = ClientOracle.accepts?(:server_entity_create, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_entity_create, cut(payload))
  end

  test "a dead player as a later arrival sees it (ServerEntityCreate with Health 0), its death and its wake" do
    corpse = %ServerEntityCreate{
      guid: 0x2000_0001,
      entity_type: 20,
      character_id: 1,
      name: "Tester",
      race: 1,
      class: 1,
      stats: [{0, 0, 0}, {10, 0, 3}, {15, 0, 1}],
      properties: [{7, 500.0, 500.0}],
      visible_items: [{24, 5, 0, 0}, {25, 135, 0, 0}],
      faction1: 167,
      faction2: 167,
      position: {61.8, -848.5, -500.3},
      rotation: {-2.75, 0.0, 0.0}
    }

    payload = ClientOracle.encode(ServerEntityCreate, corpse)
    assert :ok = ClientOracle.accepts?(:server_entity_create, payload)
    assert {:error, _} = ClientOracle.accepts?(:server_entity_create, cut(payload))

    for {dead, rez} <- [{true, 0}, {false, 250}] do
      state = ClientOracle.encode(ServerEntityDeathState, %ServerEntityDeathState{unit_id: 0x2000_0001, dead: dead, rez_health: rez})
      assert {:ok, %{consumed_bits: 70}} = ClientOracle.unpack(:server_entity_death_state, state)
      assert :ok = ClientOracle.accepts?(:server_entity_death_state, state)
    end
  end

  test "ClientResurrectAccept: the unit, the type in 7 bits, then 32 bits (the client's pack, 71 bits)" do
    bytes =
      PacketWriter.new()
      |> PacketWriter.write_uint32(0x2000_0001)
      |> PacketWriter.write_bits(1, 7)
      |> PacketWriter.write_bits(0, 32)
      |> PacketWriter.to_binary()

    assert {:ok, %ClientResurrectAccept{unit_id: 0x2000_0001, rez_type: 1, rez_data: 0}, _} =
             ClientResurrectAccept.read(PacketReader.new(bytes))
  end

  test "ClientResurrectAccept from another player's resurrection (SpellCasterLocation, 0x04)" do
    bytes =
      PacketWriter.new()
      |> PacketWriter.write_uint32(0x2000_0002)
      |> PacketWriter.write_bits(0x04, 7)
      |> PacketWriter.write_bits(0x2000_0003, 32)
      |> PacketWriter.to_binary()

    assert {:ok, %ClientResurrectAccept{unit_id: 0x2000_0002, rez_type: 0x04, rez_data: 0x2000_0003}, _} =
             ClientResurrectAccept.read(PacketReader.new(bytes))
  end
end
