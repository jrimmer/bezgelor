defmodule BezgelorProtocol.Packets.World.ClientPvpToggleFlags do
  @moduledoc """
  ClientPvpToggleFlags (0x0173): the player turns its PvP flag on or off (Lua
  `GameLib.TogglePvpFlags`). Payload: `enable`, 1 bit.
  """

  alias BezgelorProtocol.PacketReader

  @doc "Read the message: `{:ok, %{enable: boolean}}` or `{:error, reason}`."
  @spec read(binary()) :: {:ok, %{enable: boolean()}} | {:error, term()}
  def read(payload) do
    case PacketReader.read_bits(PacketReader.new(payload), 1) do
      {:ok, enable, _reader} -> {:ok, %{enable: enable == 1}}
      {:error, reason} -> {:error, reason}
    end
  end
end

defmodule BezgelorProtocol.Packets.World.ServerUnitPvpStateChange do
  @moduledoc """
  ServerUnitPvpStateChange (0x08BD): a unit's PvP flags, `unit_id` 32 bits then `flags` 3 bits.
  Bit 0 is "flagged for PvP" (Lua `Unit:IsPvpFlagged`, prerequisite 217), bit 1 "forced" (a zone
  forces PvP: `GetPvpFlagInfo().bIsForced`); bit 2 is still to decode.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, flags: 0

  @impl true
  def opcode, do: :server_unit_pvp_state_change

  @impl true
  def write(%__MODULE__{unit_id: unit_id, flags: flags}, writer) do
    {:ok, writer |> PacketWriter.write_bits(unit_id, 32) |> PacketWriter.write_bits(flags, 3)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerPvpCooldownUpdate do
  @moduledoc """
  ServerPvpCooldownUpdate (0x013E): how long (ms, uint32) the player stays flagged for PvP after
  turning the flag off or leaving a zone that forced it (Lua `GetPvpFlagInfo().nCooldown`).
  ServerPvpCooldownClear (0x013D, no payload) ends it early.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct ms: 0

  @impl true
  def opcode, do: :server_pvp_cooldown_update

  @impl true
  def write(%__MODULE__{ms: ms}, writer), do: {:ok, PacketWriter.write_bits(writer, ms, 32)}
end
