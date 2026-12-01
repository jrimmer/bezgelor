defmodule BezgelorProtocol.Handler.InputKeySetHandler do
  @moduledoc """
  Keybindings (bez-wk8o; NexusForever ClientRequestInputKeySetHandler, BiInputKeySetHandler,
  ClientSetInputKeySetHandler). Production report 30: the server answered every request with an
  empty set and dropped every save, so no player could keep a custom layout.

    * **ClientRequestInputKeySet (0x0570)**, this module: the stored set, the account's for
      character id 0, else the character in play's (`BezgelorDb.InputKeySets`); empty when none
      is stored, and the client then uses its defaults.
    * **BiInputKeySet (0x056F) from the client**, `Save`: the whole set, which replaces the
      stored one.
    * **ClientSetInputKeySet (0x0571)**, `Select`: which set the character uses, 3 the account's
      or 4 the character's (any other value is refused, as NexusForever does); stored on the
      character and sent in ServerPlayerCreate at the next login.

  A character id that is not the character in play is refused: a client can read and write
  only its own account's set and its own character's. The writes go through the character's
  write-behind queue when a character is in play (`BezgelorDb.WriteBehind`, tag `:character`),
  so a slow disk does not stall the connection; at character select they run at once. A
  malformed packet is logged and ignored, never answered with a crash.
  """

  @behaviour BezgelorProtocol.Handler

  alias BezgelorDb.{InputKeySets, WriteBehind}
  alias BezgelorProtocol.Packets.World.{BiInputKeySet, ClientRequestInputKeySet}
  alias BezgelorProtocol.{PacketReader, PacketWriter}

  require Logger

  @impl true
  def handle(payload, state) do
    case ClientRequestInputKeySet.read(PacketReader.new(payload)) do
      {:ok, packet, _reader} ->
        reply(packet.character_id, state)

      {:error, reason} ->
        Logger.warning("[Keybindings] unreadable ClientRequestInputKeySet: #{inspect(reason)}")
        {:ok, state}
    end
  end

  defp reply(character_id, state) do
    bindings =
      case owner(character_id, state) do
        {:ok, owner} ->
          WriteBehind.flush(state.session_data[:character_id], [:character])
          InputKeySets.get(owner)

        :error ->
          []
      end

    writer = PacketWriter.new()

    {:ok, writer} =
      BiInputKeySet.write(%BiInputKeySet{bindings: bindings, character_id: character_id}, writer)

    {:reply_world_encrypted, :bi_input_key_set, PacketWriter.to_binary(writer), state}
  end

  @doc """
  Whose set a character id names in this connection: `{:ok, {:account, id}}` for 0,
  `{:ok, {:character, id}}` for the character in play, `:error` for anything else.
  """
  @spec owner(non_neg_integer(), map()) :: {:ok, InputKeySets.owner()} | :error
  def owner(0, state) do
    case state.session_data[:account_id] do
      id when is_integer(id) -> {:ok, {:account, id}}
      _ -> :error
    end
  end

  def owner(character_id, state) do
    case state.session_data[:character_id] do
      ^character_id when is_integer(character_id) -> {:ok, {:character, character_id}}
      _ -> :error
    end
  end

  @doc false
  # Run a write on the character's write-behind queue when one is in play, else now.
  def write(state, key, what, fun) do
    case state.session_data[:character_id] do
      id when is_integer(id) -> WriteBehind.enqueue(id, :character, fun, key: key, what: what)
      _ -> fun.()
    end

    :ok
  end

  defmodule Save do
    @moduledoc "BiInputKeySet (0x056F) from the client: save a whole key set."
    @behaviour BezgelorProtocol.Handler

    alias BezgelorDb.InputKeySets
    alias BezgelorProtocol.Handler.InputKeySetHandler
    alias BezgelorProtocol.PacketReader
    alias BezgelorProtocol.Packets.World.BiInputKeySet

    require Logger

    @impl true
    def handle(payload, state) do
      with {:ok, packet, _reader} <- BiInputKeySet.read(PacketReader.new(payload)),
           {:ok, owner} <- InputKeySetHandler.owner(packet.character_id, state) do
        InputKeySetHandler.write(state, {:keybindings, owner}, "keybindings", fn ->
          InputKeySets.put(owner, packet.bindings)
        end)

        {:ok, state}
      else
        :error ->
          Logger.warning("[Keybindings] save for a character not in play refused")
          {:ok, state}

        {:error, reason} ->
          Logger.warning("[Keybindings] unreadable BiInputKeySet: #{inspect(reason)}")
          {:ok, state}
      end
    end
  end

  defmodule Select do
    @moduledoc "ClientSetInputKeySet (0x0571): the key set the character uses."
    @behaviour BezgelorProtocol.Handler

    alias BezgelorDb.Characters
    alias BezgelorProtocol.Handler.InputKeySetHandler
    alias BezgelorProtocol.PacketReader
    alias BezgelorProtocol.Packets.World.ClientSetInputKeySet

    require Logger

    # InputSets: Account 3, Character 4 (the only two a client may choose; NexusForever).
    @choosable [3, 4]

    @impl true
    def handle(payload, state) do
      character_id = state.session_data[:character_id]

      case ClientSetInputKeySet.read(PacketReader.new(payload)) do
        {:ok, %{input_key_set: set}, _reader}
        when set in @choosable and is_integer(character_id) ->
          InputKeySetHandler.write(state, :input_key_set, "input key set", fn ->
            Characters.set_input_key_set(character_id, set)
          end)

          {:ok, put_character_set(state, set)}

        {:ok, %{input_key_set: set}, _reader} ->
          Logger.warning(
            "[Keybindings] key set #{set} refused (character #{inspect(character_id)})"
          )

          {:ok, state}

        {:error, reason} ->
          Logger.warning("[Keybindings] unreadable ClientSetInputKeySet: #{inspect(reason)}")
          {:ok, state}
      end
    end

    # The session's character (ServerPlayerCreate reads it again only at the next login).
    defp put_character_set(state, set) do
      case state.session_data[:character] do
        %{} = character ->
          put_in(state.session_data[:character], Map.put(character, :input_key_set, set))

        _ ->
          state
      end
    end
  end
end
