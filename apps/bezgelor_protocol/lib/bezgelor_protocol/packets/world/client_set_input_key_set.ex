defmodule BezgelorProtocol.Packets.World.ClientSetInputKeySet do
  @moduledoc """
  The client chooses which key set its character uses (0x0571; NexusForever ClientSetInputKeySet).

  ## Wire Format
  input_key_set : uint32 (InputSets: 0-2 the client's defaults, 3 the account's set, 4 the
                  character's set; the client's message table gives the struct 4 bytes)
  """

  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct input_key_set: 0

  @type t :: %__MODULE__{input_key_set: non_neg_integer()}

  @impl true
  def opcode, do: :client_set_input_key_set

  @impl true
  def read(reader) do
    case PacketReader.read_uint32(reader) do
      {:ok, value, reader} -> {:ok, %__MODULE__{input_key_set: value}, reader}
      error -> error
    end
  end
end
