defmodule BezgelorProtocol.Packets.World.GuildRankSlotsTest do
  @moduledoc """
  A guild's ten rank slots as written: a rank has bit 0 of its permissions clear, a free slot is
  written with permissions 0x1. The client's GetRanks reports bit 0 inverted as `bValid`
  (0x140697551, `xor rdx, 1`), and the roster offers "add rank" only while some slot is not valid
  (GuildRoster.lua, CirclesMain.lua, CommunitiesMain.lua).
  """
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.Guild

  defp slots(ranks) do
    binary = PacketWriter.new() |> Guild.ranks(ranks) |> PacketWriter.to_binary()
    read(PacketReader.new(binary), 10)
  end

  defp read(_reader, 0), do: []

  defp read(reader, n) do
    {:ok, name, reader} = PacketReader.read_wide_string(reader)
    {:ok, permissions, reader} = PacketReader.read_bits(reader, 32)
    {:ok, _bank, reader} = PacketReader.read_uint64(reader)
    {:ok, _money, reader} = PacketReader.read_uint64(reader)
    {:ok, _repair, reader} = PacketReader.read_uint64(reader)
    [{name, permissions} | read(reader, n - 1)]
  end

  test "the slots after the guild's ranks are free: empty name, permissions 0x1" do
    leader = %{
      name: "Boss",
      permissions: 0xFFFFFFFE,
      bank_permissions: 0,
      money_limit: 0,
      repair_limit: 0
    }

    member = %{
      name: "Grunt",
      permissions: 0x800,
      bank_permissions: 0,
      money_limit: 0,
      repair_limit: 0
    }

    assert [{"Boss", 0xFFFFFFFE}, {"Grunt", 0x800} | free] = slots([leader, member])
    assert free == List.duplicate({"", 0x1}, 8)
  end

  test "a gap between ranks is a free slot" do
    rank = %{
      name: "Boss",
      permissions: 0xFFFFFFFE,
      bank_permissions: 0,
      money_limit: 0,
      repair_limit: 0
    }

    assert [{"Boss", _}, {"", 0x1}, {"Boss", _} | _] = slots([rank, nil, rank])
  end
end
