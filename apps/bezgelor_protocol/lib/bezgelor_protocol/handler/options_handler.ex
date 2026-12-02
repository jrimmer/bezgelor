defmodule BezgelorProtocol.Handler.OptionsHandler do
  @moduledoc """
  Handles ClientOptions packets (opcode 0x012B).

  Sent by the client when game options/settings change.

  ## Packet Structure (from NexusForever)

  - Type: uint32 (OptionType enum)
  - NewValue: uint32

  ## OptionType Values

  - Casting: NewValue is a bitmask of CastingOptionFlags
  - SharedChallenge: NewValue indicates whether to allow shared challenges
  - Other types have their own interpretations
  """

  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader

  require Logger

  @impl true
  def handle(payload, state) do
    reader = PacketReader.new(payload)

    with {:ok, option_type, reader} <- PacketReader.read_uint32(reader),
         {:ok, new_value, _reader} <- PacketReader.read_uint32(reader) do
      Logger.debug(
        "[Options] Type: #{option_type}, Value: #{new_value}"
      )

      # Store option in session for reference
      options = get_in(state.session_data, [:options]) || %{}
      options = Map.put(options, option_type, new_value)
      state = put_in(state.session_data[:options], options)

      # TODO: Persist options to database
      # TODO: Apply option effects (e.g., casting options)

      {:ok, state}
    else
      {:error, reason} ->
        Logger.warning("[Options] Failed to parse: #{inspect(reason)}")
        {:ok, state}
    end
  end

  @doc false
  # The player's combat options, kept in the session with the other options. Keys: an OptionType
  # number (0, the casting options, as ClientOptions sends it) or the atoms `:combat_log_disable_others`
  # (0 or 1) and `:combat_log_disables` (14 bits). They are kept, not used: the client filters its own
  # combat log and sends the values again after every world change and when they change.
  def put_option(state, key, value) do
    options = get_in(state.session_data, [:options]) || %{}
    put_in(state.session_data[:options], Map.put(options, key, value))
  end

  defmodule CombatOptions do
    @moduledoc """
    ClientCombatOptions (0x00D5): after every world change the client sends its
    combat preferences together, 19 bits (3 bytes): the casting options (4 bits,
    OptionType 0 of ClientOptions), whether the combat log hides other players
    (1 bit, 0 or 1 as in ClientCombatLogDisableOthers) and the combat log
    categories it hides (14 bits, as ClientCombatLogDisables). The client
    filters its own log; the server keeps the values in the session and does
    not use them.
    """
    @behaviour BezgelorProtocol.Handler

    alias BezgelorProtocol.Handler.OptionsHandler
    alias BezgelorProtocol.PacketReader

    require Logger

    @impl true
    def handle(payload, state) do
      r = PacketReader.new(payload)

      with {:ok, casting, r} <- PacketReader.read_bits(r, 4),
           {:ok, others, r} <- PacketReader.read_bits(r, 1),
           {:ok, disables, _r} <- PacketReader.read_bits(r, 14) do
        {:ok,
         state
         |> OptionsHandler.put_option(0, casting)
         |> OptionsHandler.put_option(:combat_log_disable_others, others)
         |> OptionsHandler.put_option(:combat_log_disables, disables)}
      else
        {:error, reason} ->
          Logger.warning("[Options] Failed to parse ClientCombatOptions: #{inspect(reason)}")
          {:ok, state}
      end
    end
  end

  defmodule CombatLogDisableOthers do
    @moduledoc "ClientCombatLogDisableOthers (0x0248): u32 (0 or 1), the combat log hides other players' entries."
    @behaviour BezgelorProtocol.Handler

    require Logger

    @impl true
    def handle(<<value::little-32, _::binary>>, state),
      do: {:ok, BezgelorProtocol.Handler.OptionsHandler.put_option(state, :combat_log_disable_others, value)}

    def handle(payload, state) do
      Logger.warning("[Options] Failed to parse ClientCombatLogDisableOthers: #{byte_size(payload)} bytes")
      {:ok, state}
    end
  end

  defmodule CombatLogDisables do
    @moduledoc "ClientCombatLogDisables (0x0249): u32, a bit per combat log category the log hides."
    @behaviour BezgelorProtocol.Handler

    require Logger

    @impl true
    def handle(<<value::little-32, _::binary>>, state),
      do: {:ok, BezgelorProtocol.Handler.OptionsHandler.put_option(state, :combat_log_disables, value)}

    def handle(payload, state) do
      Logger.warning("[Options] Failed to parse ClientCombatLogDisables: #{byte_size(payload)} bytes")
      {:ok, state}
    end
  end
end
