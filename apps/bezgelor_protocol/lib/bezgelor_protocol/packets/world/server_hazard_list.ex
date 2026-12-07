defmodule BezgelorProtocol.Packets.World.ServerHazardList do
  @moduledoc """
  ServerHazardList (0x010A): the hazard meters the player sees (Lua
  `HazardsLib.GetHazardActiveList`), sent whole with every change. A uint32 count, then per
  hazard:

      id 14 | hazard type 3 | meter f32 | max f32 | unit 32 | 18 bits | tooltip text 32 |
      32 bits | 5 flags

  The unit is 0xFFFFFFFF for a meter on the player itself, the 18 bits and the second uint32
  are 0, and the flags of a plain meter are `[0, 0, 1, 0, 0]` (the second set for a
  Hazard.tbl row with flag 1). Each list is followed by a `ServerHazardAction` saying what
  changed.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct hazards: []

  @impl true
  def opcode, do: :server_hazard_list

  @impl true
  def write(%__MODULE__{hazards: hazards}, writer) do
    writer = PacketWriter.write_bits(writer, length(hazards), 32)

    {:ok,
     Enum.reduce(hazards, writer, fn h, w ->
       w =
         w
         |> PacketWriter.write_bits(h.id, 14)
         |> PacketWriter.write_bits(h.type, 3)
         |> PacketWriter.write_float32_bits(h.meter * 1.0)
         |> PacketWriter.write_float32_bits(h.max * 1.0)
         |> PacketWriter.write_bits(Map.get(h, :unit, 0xFFFFFFFF), 32)
         |> PacketWriter.write_bits(0, 18)
         |> PacketWriter.write_bits(Map.get(h, :tooltip, 0), 32)
         |> PacketWriter.write_bits(0, 32)

       Enum.reduce(Map.get(h, :flags, [0, 0, 1, 0, 0]), w, &PacketWriter.write_bits(&2, &1, 1))
     end)}
  end
end
