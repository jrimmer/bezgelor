defmodule BezgelorProtocol.Packets.World.ServerFortuneCards do
  @moduledoc """
  ServerFortuneCards (0x03D1): the Fortunes game's three cards.

  `count` 3 bits (3 in a game, 0 before one), two 2-bit fields (0), `mode`
  2 bits (1), a 2-bit field (0), the three cards (AccountItem ids, uint32
  each; 0 when there is no game), then a bit per card already turned. 108 bits.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct cards: [], mode: 1, turned: [false, false, false]

  @impl true
  def opcode, do: :server_fortune_cards

  @impl true
  def write(%__MODULE__{cards: cards, mode: mode, turned: turned}, writer) do
    slots = Enum.take(cards ++ [0, 0, 0], 3)
    mode = if cards == [], do: 0, else: mode

    writer =
      writer
      |> PacketWriter.write_bits(length(cards), 3)
      |> PacketWriter.write_bits(0, 2)
      |> PacketWriter.write_bits(mode, 2)
      |> PacketWriter.write_bits(0, 2)

    writer = Enum.reduce(slots, writer, &PacketWriter.write_uint32_bits(&2, &1))
    {:ok, Enum.reduce(turned, writer, &PacketWriter.write_bits(&2, if(&1, do: 1, else: 0), 1))}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerFortuneCardUpdate do
  @moduledoc """
  ServerFortuneCardUpdate (0x03CF): a card was turned over. `ok` 1 bit,
  `state` 3 bits (3 while the game goes on, 0 once the last card is turned,
  which ends it), then a bit per card that is turned (card 0 first; all 0 at
  the end). 7 bits.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct ok: true, state: 3, turned: [false, false, false]

  @impl true
  def opcode, do: :server_fortune_card_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_bits(if(p.ok, do: 1, else: 0), 1)
      |> PacketWriter.write_bits(p.state, 3)

    {:ok, Enum.reduce(p.turned, writer, &PacketWriter.write_bits(&2, if(&1, do: 1, else: 0), 1))}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerFortuneRewards do
  @moduledoc """
  ServerFortuneRewards (0x03D2): the rewards a Fortunes game can give, for the
  window's list: a count (uint32) and the Item2 ids (uint32 each), then three
  more lists the window has, each left empty (a uint32 count of 0).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct items: []

  @impl true
  def opcode, do: :server_fortune_rewards

  @impl true
  def write(%__MODULE__{items: items}, writer) do
    writer = PacketWriter.write_uint32_bits(writer, length(items))
    writer = Enum.reduce(items, writer, &PacketWriter.write_uint32_bits(&2, &1))
    {:ok, Enum.reduce(1..3, writer, fn _, w -> PacketWriter.write_uint32_bits(w, 0) end)}
  end
end
