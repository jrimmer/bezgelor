defmodule BezgelorProtocol.Handler.FortuneHandler do
  @moduledoc """
  The Fortunes card game (`BezgelorWorld.Fortune`): the window opening
  (ClientFortuneNotifyStorefront 0x03D3, ClientFortuneNotifyGame 0x0793, no
  payload) gets the game in progress, if any, and the reward list. `Start`
  and `FlipCard` below handle the game itself.
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.Fortune]}

  alias BezgelorProtocol.{Connection, PacketWriter}

  @impl true
  def handle(_payload, state) do
    send_all(BezgelorWorld.Fortune.window_packets(state.session_data[:fortune]))
    {:ok, state}
  end

  @doc false
  def send_all(packets) do
    Enum.each(packets, fn
      %mod{} = packet ->
        {:ok, writer} = mod.write(packet, PacketWriter.new())
        Connection.send_packet(self(), mod.opcode(), PacketWriter.to_binary(writer))

      {opcode, bin} when is_binary(bin) ->
        Connection.send_packet(self(), opcode, bin)

      _ ->
        :ok
    end)
  end

  defmodule Start do
    @moduledoc "ClientFortuneStart (0x03D4, no payload): spend a Fortune Coin and deal three cards."
    @behaviour BezgelorProtocol.Handler
    @compile {:no_warn_undefined, [BezgelorWorld.Fortune]}

    alias BezgelorProtocol.Handler.FortuneHandler
    alias BezgelorProtocol.Packets.World.ServerFortuneCards

    @impl true
    def handle(_payload, state) do
      with nil <- state.session_data[:fortune],
           account_id when is_integer(account_id) <- state.session_data[:account_id],
           {:ok, game, packets} <- BezgelorWorld.Fortune.start(account_id) do
        FortuneHandler.send_all(packets)
        {:ok, put_in(state.session_data[:fortune], game)}
      else
        # A game already open: show it again. No coin: an empty hand, so the window doesn't wait.
        %{} = game ->
          FortuneHandler.send_all([%ServerFortuneCards{cards: game.cards, turned: game.turned}])
          {:ok, state}

        _ ->
          FortuneHandler.send_all([%ServerFortuneCards{}])
          {:ok, state}
      end
    end
  end

  defmodule FlipCard do
    @moduledoc "ClientFortuneFlipCard (0x03CD): uint32 card index (0-2). Turns the card and gives what it is."
    @behaviour BezgelorProtocol.Handler
    @compile {:no_warn_undefined, [BezgelorWorld.Fortune]}

    alias BezgelorProtocol.Handler.FortuneHandler

    @impl true
    def handle(<<index::little-32, _::binary>>, state) do
      with %{} = game <- state.session_data[:fortune],
           %{id: character_id} <- state.session_data[:character],
           {:ok, game, update, card} <- BezgelorWorld.Fortune.turn(game, index) do
        owner = %{account_id: state.session_data[:account_id], character_id: character_id}
        FortuneHandler.send_all([update | BezgelorWorld.Fortune.deliver(owner, card)])
        {:ok, put_in(state.session_data[:fortune], game)}
      else
        _ -> {:ok, state}
      end
    end

    def handle(_payload, state), do: {:ok, state}
  end
end
