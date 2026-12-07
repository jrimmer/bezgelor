defmodule BezgelorProtocol.Packets.World.ServerItemFlags do
  @moduledoc """
  ServerItemFlags (0x0567): an item's flags changed.

  NexusForever layout: `ItemGuid` u64, `Flags` 8 bits, ItemFlags: Soulbound 0x01, Unknown02,
  Unknown04, NotReturnable 0x08, NotSalvageable 0x10, VendorWontBuy 0x20, AccountTradeable 0x40,
  NotTradeable 0x80 (the same flags an item carries in its network data, `NetworkItem`). Sent
  when an item binds (bind on equip, `BezgelorWorld.Inventory`), so the client stops asking.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct [:guid, flags: 0]

  @doc "ItemFlags Soulbound."
  @spec soulbound() :: 0x01
  def soulbound, do: 0x01

  @impl true
  def opcode, do: :server_item_flags

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok, writer |> PacketWriter.write_uint64(p.guid) |> PacketWriter.write_bits(p.flags, 8)}
  end
end
