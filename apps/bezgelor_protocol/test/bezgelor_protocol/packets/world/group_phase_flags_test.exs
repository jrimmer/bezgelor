defmodule BezgelorProtocol.Packets.World.GroupPhaseFlagsTest do
  @moduledoc """
  ServerGroupMemberStatUpdate carries the member's phase flags, which the client ANDs with the
  player's own (1 by default) for `GroupLib.GetMemberVisibility`; 0 marked every group member as
  in another phase (production reports 351, 674).
  """
  use ExUnit.Case, async: true

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerGroupMemberStatUpdate

  defp skip(reader, bits) do
    {:ok, _value, reader} = PacketReader.read_bits(reader, bits)
    reader
  end

  test "both phase flags are 1, the phase every player starts in" do
    packet = %ServerGroupMemberStatUpdate{
      group_id: 7,
      target: {1, 202},
      character: %{level: 4, group_member_id: 2, health: 500, health_max: 700, path: 2}
    }

    {:ok, writer} = ServerGroupMemberStatUpdate.write(packet, PacketWriter.new())

    # GroupId 64, identity (realm 14, id 64), Level 7, EffectiveLevel 7, Unk1 17,
    # GroupMemberId 16, 5 x {16, 8}, 12 packed floats x 16.
    reader =
      writer
      |> PacketWriter.to_binary()
      |> PacketReader.new()
      |> skip(64)
      |> skip(14)
      |> skip(64)
      |> skip(7)
      |> skip(7)
      |> skip(17)
      |> skip(16)
      |> skip(5 * 24)
      |> skip(12 * 16)

    {:ok, phase_flags1, reader} = PacketReader.read_bits(reader, 32)
    {:ok, phase_flags2, reader} = PacketReader.read_bits(reader, 32)
    {:ok, path, _reader} = PacketReader.read_bits(reader, 3)

    assert {phase_flags1, phase_flags2, path} == {1, 1, 2}
  end
end
