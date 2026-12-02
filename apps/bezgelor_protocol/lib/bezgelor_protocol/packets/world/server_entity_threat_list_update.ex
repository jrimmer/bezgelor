defmodule BezgelorProtocol.Packets.World.ServerEntityThreatListUpdate do
  @moduledoc """
  ServerEntityThreatListUpdate (0x0909): the top of a creature's threat list. The client keeps it
  for the player's current target and raises the add-on event `TargetThreatListUpdated`; no
  window of the stock interface shows it.

  `unit_id` uint32, then five unit ids (uint32) and their five threat values
  (uint32), highest first; unused places are 0 and the client stops at the first id 0.
  `entries` is a list of `{unit_id, threat}`; only the first five are written.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @places 5
  @max_value 0xFFFFFFFF

  defstruct unit_id: 0, entries: []

  @doc "How many units the message lists."
  @spec places() :: pos_integer()
  def places, do: @places

  @impl true
  def opcode, do: :server_entity_threat_list_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    entries = Enum.take(p.entries, @places)
    places = entries ++ List.duplicate({0, 0}, @places - length(entries))

    writer = PacketWriter.write_uint32(writer, p.unit_id)

    writer =
      Enum.reduce(places, writer, fn {guid, _}, w -> PacketWriter.write_uint32(w, guid) end)

    {:ok, Enum.reduce(places, writer, &write_threat/2)}
  end

  defp write_threat({_guid, threat}, writer),
    do: PacketWriter.write_uint32(writer, threat |> max(0) |> min(@max_value))
end
