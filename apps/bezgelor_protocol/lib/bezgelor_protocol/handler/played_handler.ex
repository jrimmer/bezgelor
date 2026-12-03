defmodule BezgelorProtocol.Handler.PlayedHandler do
  @moduledoc """
  Handles ClientPlayedRequest (0x0693, no payload): `/played`. Replies with
  ServerPlayedResponse: the character's creation, and its time played this
  session, in all and at its level (`BezgelorWorld.PlayedTime`).
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.PlayedTime]}

  alias BezgelorProtocol.{Connection, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerPlayedResponse

  @impl true
  def handle(_payload, state) do
    with %{id: character_id} <- state.session_data[:character],
         %{} = character <- BezgelorDb.Characters.get_character(character_id) do
      {session, pending} = BezgelorWorld.PlayedTime.session(character_id)

      packet = %ServerPlayedResponse{
        created_at: ServerPlayedResponse.filetime(character.inserted_at),
        session: session,
        total: (character.time_played_total || 0) + pending,
        level: (character.time_played_level || 0) + pending
      }

      {:ok, writer} = ServerPlayedResponse.write(packet, PacketWriter.new())
      Connection.send_packet(self(), :server_played_response, PacketWriter.to_binary(writer))
    end

    {:ok, state}
  end
end
