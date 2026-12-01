defmodule BezgelorProtocol.Packets.World.ClientVendorPurchase do
  @moduledoc "ClientVendorPurchase (0x00BE): `VendorIndex u32, VendorItemQty u32` (NexusForever)."
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct [:vendor_index, :vendor_item_qty]

  @impl true
  def opcode, do: :client_vendor_purchase

  @impl true
  def read(reader) do
    with {:ok, index, reader} <- PacketReader.read_uint32(reader),
         {:ok, qty, reader} <- PacketReader.read_uint32(reader) do
      {:ok, %__MODULE__{vendor_index: index, vendor_item_qty: qty}, reader}
    end
  end
end

defmodule BezgelorProtocol.Packets.World.ClientVendorSell do
  @moduledoc """
  ClientSellItemToVendor (0x0166), NexusForever `ClientVendorSell`:
  `ItemLocation, Quantity u32`.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.Packets.World.ClientItemMove

  defstruct [:item_location, :quantity]

  @impl true
  def opcode, do: :client_sell_item_to_vendor

  @impl true
  def read(reader) do
    with {:ok, location, reader} <- ClientItemMove.read_location(reader),
         {:ok, quantity, reader} <- PacketReader.read_uint32(reader) do
      {:ok, %__MODULE__{item_location: location, quantity: quantity}, reader}
    end
  end
end

defmodule BezgelorProtocol.Packets.World.ClientSellJunkToVendor do
  @moduledoc """
  ClientSellJunkToVendor (0x0167): the Vendor window's Sell Junk button and its auto-sell-junk
  option (`SellJunkToVendor()`, Vendor.lua `OnSellJunk` and `OnInvokeVendorWindow`). The message
  carries nothing: the client's message table gives it the pack function it shares with
  ClientLogoutConfirm (`0x140001ba0`, which writes no bits). NexusForever has no message for it.
  Whatever bytes arrive are ignored.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  defstruct []

  @impl true
  def opcode, do: :client_sell_junk_to_vendor

  @impl true
  def read(reader), do: {:ok, %__MODULE__{}, reader}
end

defmodule BezgelorProtocol.Packets.World.ClientBuybackItemFromVendor do
  @moduledoc "ClientBuybackItemFromVendor (0x00BB): `UniqueId u32` (NexusForever)."
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct [:unique_id]

  @impl true
  def opcode, do: :client_buyback_item_from_vendor

  @impl true
  def read(reader) do
    with {:ok, id, reader} <- PacketReader.read_uint32(reader) do
      {:ok, %__MODULE__{unique_id: id}, reader}
    end
  end
end
