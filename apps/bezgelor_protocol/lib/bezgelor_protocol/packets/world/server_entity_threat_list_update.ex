defmodule BezgelorProtocol.Packets.World.ServerEntityThreatListUpdate do
  @moduledoc """
  ServerEntityThreatListUpdate (0x0909): the top of a creature's threat list,
  for the client's threat meter.

  `unit_id` uint32, then five unit ids (uint32) and their five threat values
  (uint32), highest first; unused places are 0.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @places 5

  defstruct unit_id: 0, entries: []

  @impl true
  def opcode, do: :server_entity_threat_list_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    entries = Enum.take(p.entries, @places)
    padding = List.duplicate({0, 0}, @places - length(entries))
    places = entries ++ padding

    writer = PacketWriter.write_uint32(writer, p.unit_id)
    writer = Enum.reduce(places, writer, fn {guid, _}, w -> PacketWriter.write_uint32(w, guid) end)
    writer = Enum.reduce(places, writer, fn {_, threat}, w -> PacketWriter.write_uint32(w, threat |> round() |> max(0) |> min(0xFFFFFFFF)) end)
    {:ok, writer}
  end
end
