defmodule BezgelorProtocol.Packets.World.ServerWarPlotPlugState do
  @moduledoc """
  ServerWarPlotPlugState (0x0958): the plugs of the player's Warplot during a match. The client keeps the list
  and fires WarplotBattleStateChanged; `MatchingGameLib.GetWarplotBattleState` returns it to the WarpartyBattle
  window (`nPlugIndex`, `nCurrentHealth`, `nMaxHealth`, `nUpgradeTier`).

  Layout: a u32 and two u16 (`header`, not read by the window; 0 here), a count (u8), then per plug: its index
  (u8, the plot's plug slot), current and max health (u32 each) and upgrade tier (2 bits).
  """
  @behaviour BezgelorProtocol.Packet.Writable
  alias BezgelorProtocol.PacketWriter

  defstruct header: {0, 0, 0}, plugs: []

  @impl true
  def opcode, do: :server_war_plot_plug_state

  @impl true
  def write(%__MODULE__{header: {a, b, c}, plugs: plugs}, writer) do
    writer =
      writer
      |> PacketWriter.write_bits(a, 32)
      |> PacketWriter.write_bits(b, 16)
      |> PacketWriter.write_bits(c, 16)
      |> PacketWriter.write_bits(length(plugs), 8)

    writer =
      Enum.reduce(plugs, writer, fn plug, w ->
        w
        |> PacketWriter.write_bits(plug.index, 8)
        |> PacketWriter.write_bits(plug.health, 32)
        |> PacketWriter.write_bits(plug.max_health, 32)
        |> PacketWriter.write_bits(plug.tier, 2)
      end)

    {:ok, PacketWriter.flush_bits(writer)}
  end
end
