defmodule BezgelorProtocol.Packets.Realm.ServerRealmMessages do
  @moduledoc """
  Server broadcast messages shown to player.

  Can contain multiple indexed messages for server announcements.

  ## Packet Structure

  | Field | Type | Description |
  |-------|------|-------------|
  | count | uint32 | Number of messages |
  | messages[] | array | Array of messages |

  Each message (decompiled client, 0x0763 / 0x0762; NexusForever agrees):
  | Field | Type | Description |
  |-------|------|-------------|
  | index | uint32 | Message index |
  | string_count | 8 bits | Number of strings |
  | strings[] | wide_string | The text, one string per client language |

  `GetLastRealmMessages` (client 16042) reads the string at the client's language index with no
  bounds check, so a message needs a string for every client language. An empty string falls back
  to the first.

  A `Message` carries `messages` (one string per language); `message` alone is sent as one string.
  """

  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defmodule Message do
    @moduledoc "A single realm message."
    defstruct [:index, :message, messages: []]

    @type t :: %__MODULE__{
            index: non_neg_integer(),
            message: String.t() | nil,
            messages: [String.t()]
          }

    @doc "The strings of a message: `messages` if given, else the single `message`."
    @spec lines(t()) :: [String.t()]
    def lines(%__MODULE__{messages: [_ | _] = lines}), do: lines
    def lines(%__MODULE__{message: nil}), do: []
    def lines(%__MODULE__{message: line}), do: [line]
  end

  defstruct messages: []

  @type t :: %__MODULE__{
          messages: [Message.t()]
        }

  @impl true
  def opcode, do: :server_realm_messages

  @impl true
  @spec write(t(), PacketWriter.t()) :: {:ok, PacketWriter.t()}
  def write(%__MODULE__{} = packet, writer) do
    # One continuous bit stream, no byte alignment between fields.
    writer = PacketWriter.write_uint32_bits(writer, length(packet.messages))

    writer =
      Enum.reduce(packet.messages, writer, fn msg, w ->
        lines = Message.lines(msg)

        w
        |> PacketWriter.write_uint32_bits(msg.index)
        |> PacketWriter.write_bits(length(lines), 8)
        |> then(fn w -> Enum.reduce(lines, w, &PacketWriter.write_wide_string(&2, &1)) end)
      end)

    {:ok, PacketWriter.flush_bits(writer)}
  end
end
