defmodule BezgelorProtocol.Handler.WhiteOutFinishedHandler do
  @moduledoc """
  ClientCinematicWhiteOutFinished (0x0721, no payload): the client's screen has
  faded to white for a teleport within the world; the player is moved now
  (`BezgelorProtocol.Teleport.white_out_finished/1`).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.{Connection, Teleport}

  @impl true
  def handle(_payload, state) do
    {:ok, packets, state} = Teleport.white_out_finished(state)
    for {opcode, data} <- packets, do: Connection.send_packet(self(), opcode, data)
    {:ok, state}
  end
end
