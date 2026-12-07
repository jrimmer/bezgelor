defmodule BezgelorProtocol.Packets.World.ServerWorldEventState do
  @moduledoc """
  ServerWorldEventState (0x036F): one world event turned on or off for the player.

    * `event_id` - uint32, the event (Deradune's Bloodsky is 37);
    * `removed` - 1 bit, set when the event ends.

  The player keeps the set of running events: prerequisite 18 tests an id in it, and the
  ClientEvent rows of type 3 whose `eventData` is that id play while it runs. The server
  sends every running event when the player enters a world and each change after.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct event_id: 0, removed: false

  @impl true
  def opcode, do: :server_world_event_state

  @impl true
  def write(%__MODULE__{event_id: id, removed: removed}, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(id, 32)
     |> PacketWriter.write_bits(if(removed, do: 1, else: 0), 1)}
  end
end
