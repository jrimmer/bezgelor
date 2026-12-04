defmodule BezgelorProtocol.Packets.World.ServerAbilityRemove do
  @moduledoc """
  ServerAbilityRemove (0x014A): an ability item leaves the client's Ability slots.

  ```
  location  : 9 bits (InventoryLocation, Ability = 4)
  bag_index : uint32
  ```

  The client keeps its ability items in a list of its own, by Ability slot (`bag_index`),
  apart from its other items. This message empties a slot of that list (handler 0x1403ef00e
  calls 0x1403b7e80, which reads the bag index only). ServerItemDelete looks an item up by
  guid among the other items only, so it leaves an ability item where it is.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @ability_location 4

  defstruct location: @ability_location, bag_index: 0

  @impl true
  def opcode, do: :server_ability_remove

  @impl true
  def write(%__MODULE__{location: location, bag_index: index}, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(location, 9)
     |> PacketWriter.write_uint32(index)}
  end
end
