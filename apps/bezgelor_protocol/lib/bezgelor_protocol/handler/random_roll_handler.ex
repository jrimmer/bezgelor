defmodule BezgelorProtocol.Handler.RandomRollHandler do
  @moduledoc """
  Handles ClientRandomRollRequest (0x071B): `/roll`, `/roll max` or
  `/roll min max` (1-100 with no argument, min 1 with one). Layout: an identity
  (realm id 14 bits, character id 64 bits, left 0 by the client), `min`, `max`
  and a third uint32 (0), uint32 each.

  The roll is drawn here, both ends included, and the roller and every member of
  the roller's group, wherever they are, get ServerRandomRollResponse: the client
  shows a roll only of its own character or of a member of its current group (it
  matches the identity in the message), whatever the distance. Like the client, a
  range with `min` above `max` or `max` above 1,000,000 is refused and nothing is sent.
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.Group.Manager, BezgelorWorld.WorldManager]}

  alias BezgelorProtocol.{Connection, PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerRandomRollResponse

  @max_roll 1_000_000

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, min, max} <- read(payload),
         {:ok, result} <- roll(min, max),
         guid when not is_nil(guid) <- session[:entity_guid],
         %{id: character_id} <- session[:character] do
      announce(character_id, %ServerRandomRollResponse{
        realm_id: BezgelorCore.Realm.id(),
        character_id: character_id,
        min: min,
        max: max,
        result: result
      })
    end

    {:ok, state}
  end

  @doc "`{:ok, min, max}` from the request."
  def read(payload) do
    r = PacketReader.new(payload)

    with {:ok, _realm_id, r} <- PacketReader.read_bits(r, 14),
         {:ok, _character_id, r} <- PacketReader.read_bits(r, 64),
         {:ok, min, r} <- PacketReader.read_bits(r, 32),
         {:ok, max, _r} <- PacketReader.read_bits(r, 32) do
      {:ok, min, max}
    end
  end

  @doc "A roll between `min` and `max` included, or `:error` for a range the client refuses too."
  def roll(min, max) when min <= max and max <= @max_roll,
    do: {:ok, min + :rand.uniform(max - min + 1) - 1}

  def roll(_min, _max), do: :error

  # The roller and its group, each on its own connection (a member who is offline has none).
  defp announce(character_id, packet) do
    {:ok, writer} = ServerRandomRollResponse.write(packet, PacketWriter.new())
    data = PacketWriter.to_binary(writer)

    for member <- Enum.uniq([character_id | BezgelorWorld.Group.Manager.members(character_id)]),
        %{connection_pid: pid} <- [BezgelorWorld.WorldManager.get_session_by_character(member)] do
      Connection.send_packet(pid, ServerRandomRollResponse.opcode(), data)
    end

    :ok
  end
end
