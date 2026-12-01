defmodule BezgelorProtocol.Packets.World.BiInputKeySet do
  @moduledoc """
  Bidirectional keybinding data packet.

  Contains a list of keybindings for the account or character.
  Sent in response to ClientRequestInputKeySet.

  ## Wire Format
  bindings_count : uint32
  bindings[]     : Binding struct (complex)
  character_id   : uint64

  ## Binding struct (each ~50 bytes)
  input_action_id : 14 bits
  device_enum_00  : uint32
  device_enum_01  : uint32
  device_enum_02  : uint32
  code_00         : uint32
  code_01         : uint32
  code_02         : uint32
  meta_keys_00    : uint32
  meta_keys_01    : uint32
  meta_keys_02    : uint32
  event_type_00   : uint32
  event_type_01   : uint32
  event_type_02   : uint32
  """

  # Both directions: written to the client, read from it (`read/1`; Packet.Readable is not
  # declared, its opcode/0 callback would clash with Packet.Writable's).
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.{PacketReader, PacketWriter}

  # The client sends a whole key set when it saves one (NexusForever BiInputKeySetHandler), one
  # binding per input action: InputAction.tbl has 210 rows (highest id 222). A count above this is
  # refused before anything is read, so a forged count cannot make the server loop or allocate.
  @max_bindings 256

  @uint32_fields ~w(device_enum_00 device_enum_01 device_enum_02 code_00 code_01 code_02
                    meta_keys_00 meta_keys_01 meta_keys_02 event_type_00 event_type_01
                    event_type_02)a

  defstruct bindings: [],
            character_id: 0

  @doc "The most bindings a client save may carry."
  def max_bindings, do: @max_bindings

  @type binding :: %{
          input_action_id: non_neg_integer(),
          device_enum_00: non_neg_integer(),
          device_enum_01: non_neg_integer(),
          device_enum_02: non_neg_integer(),
          code_00: non_neg_integer(),
          code_01: non_neg_integer(),
          code_02: non_neg_integer(),
          meta_keys_00: non_neg_integer(),
          meta_keys_01: non_neg_integer(),
          meta_keys_02: non_neg_integer(),
          event_type_00: non_neg_integer(),
          event_type_01: non_neg_integer(),
          event_type_02: non_neg_integer()
        }

  @type t :: %__MODULE__{
          bindings: [binding()],
          character_id: non_neg_integer()
        }

  @impl true
  def opcode, do: :bi_input_key_set

  @impl true
  def write(%__MODULE__{} = packet, writer) do
    writer =
      writer
      |> PacketWriter.write_uint32(length(packet.bindings))
      |> write_bindings(packet.bindings)
      |> PacketWriter.write_uint64(packet.character_id)

    {:ok, writer}
  end

  @doc """
  Read a key set the client saves: the count, the bindings, then the character id (0 = the
  account's set). `{:error, :too_many_bindings}` for a count above `max_bindings/0`, `{:error,
  :eof}` for a short packet.
  """
  def read(reader) do
    with {:ok, count, reader} <- PacketReader.read_uint32(reader),
         :ok <- if(count <= @max_bindings, do: :ok, else: {:error, :too_many_bindings}),
         {:ok, bindings, reader} <- read_bindings(reader, count, []),
         {:ok, character_id, reader} <- PacketReader.read_uint64(reader) do
      {:ok, %__MODULE__{bindings: bindings, character_id: character_id}, reader}
    end
  end

  defp read_bindings(reader, 0, acc), do: {:ok, Enum.reverse(acc), reader}

  defp read_bindings(reader, n, acc) do
    with {:ok, action_id, reader} <- PacketReader.read_bits(reader, 14),
         {:ok, values, reader} <- read_uint32s(reader, @uint32_fields, []) do
      binding = Map.new([{:input_action_id, action_id} | values])
      read_bindings(reader, n - 1, [binding | acc])
    end
  end

  defp read_uint32s(reader, [], acc), do: {:ok, acc, reader}

  defp read_uint32s(reader, [field | rest], acc) do
    case PacketReader.read_uint32(reader) do
      {:ok, value, reader} -> read_uint32s(reader, rest, [{field, value} | acc])
      error -> error
    end
  end

  defp write_bindings(writer, []), do: writer

  defp write_bindings(writer, [binding | rest]) do
    writer
    |> PacketWriter.write_bits(binding.input_action_id, 14)
    |> PacketWriter.write_uint32(binding.device_enum_00)
    |> PacketWriter.write_uint32(binding.device_enum_01)
    |> PacketWriter.write_uint32(binding.device_enum_02)
    |> PacketWriter.write_uint32(binding.code_00)
    |> PacketWriter.write_uint32(binding.code_01)
    |> PacketWriter.write_uint32(binding.code_02)
    |> PacketWriter.write_uint32(binding.meta_keys_00)
    |> PacketWriter.write_uint32(binding.meta_keys_01)
    |> PacketWriter.write_uint32(binding.meta_keys_02)
    |> PacketWriter.write_uint32(binding.event_type_00)
    |> PacketWriter.write_uint32(binding.event_type_01)
    |> PacketWriter.write_uint32(binding.event_type_02)
    |> write_bindings(rest)
  end
end
