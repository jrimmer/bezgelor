defmodule BezgelorProtocol.Packets.World.ServerUnitStealth do
  @moduledoc """
  Server message 0x08F5 (not named by NexusForever; named here for what the client does with
  it): a unit's stealth state changed.

  `unit_id` uint32, `stealthed` 1 bit (WildStar64 unpack 0x14007c340). The handler (HandleGameMessage
  case 0x08F5, 0x1403edea5) looks the unit up and calls its virtual method at slot 0xB0
  (0x14047dcf0), which sets the unit's stealth level (unit + 0x54) to 2 for stealthed and 1
  otherwise, shows or hides the unit's model and tracks, and tells the UI (UnitCreated or
  UnitDestroyed for a unit the player is not friends with). The same method is what a
  ServerEntityCreate with create flag 0x10 (IsStealthed) calls on creation (0x140456960).

  The client's own Stealth prerequisite (type 116, `Prerequisite` 13653 of Analyze Weakness) reads
  that value (`unit + 0x54 > 1`, 0x1404a2100 case 0x74), and so do its movement and animation. A
  stealth aura alone (ServerSpellGo with effect type 83) does not set it: the method has one
  vtable slot and nothing else in the client was found to call it.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, stealthed: false

  @impl true
  def opcode, do: :server_unit_stealth

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.unit_id)
     |> PacketWriter.write_bits(if(p.stealthed, do: 1, else: 0), 1)}
  end
end
