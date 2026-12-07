defmodule BezgelorProtocol.Packets.World.ServerPrimalMatrix do
  @moduledoc """
  ServerPrimalMatrix (0x06DF): the player's whole Primal Matrix. A uint32 count, the PrimalMatrixNode
  ids (uint32 each), their allocations (one byte each), then the AMP points the matrix grants
  (uint32: the sum of its type-3 rewards, allocations x value). Every node not listed has 0
  allocations. The client answers every ClientPrimalMatrixSave with it.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct nodes: [], amp_points: 0

  @impl true
  def opcode, do: :server_primal_matrix

  @impl true
  def write(%__MODULE__{nodes: nodes, amp_points: amp}, writer) do
    writer = PacketWriter.write_bits(writer, length(nodes), 32)
    writer = Enum.reduce(nodes, writer, fn {id, _}, w -> PacketWriter.write_bits(w, id, 32) end)
    writer = Enum.reduce(nodes, writer, fn {_, n}, w -> PacketWriter.write_bits(w, n, 8) end)
    {:ok, PacketWriter.write_bits(writer, amp, 32)}
  end
end

defmodule BezgelorProtocol.Packets.World.ClientPrimalMatrixSave do
  @moduledoc """
  ClientPrimalMatrixSave (0x0072): the allocations the player adds. A uint32 count, the
  PrimalMatrixNode ids (uint32 each), then the allocations to add to each (one byte each).
  """

  alias BezgelorProtocol.PacketReader

  @doc "Read the message: `{:ok, [{node_id, added}]}` or `{:error, reason}`."
  @spec read(binary()) :: {:ok, [{non_neg_integer(), non_neg_integer()}]} | {:error, term()}
  def read(payload) do
    with {:ok, count, r} <- PacketReader.read_bits(PacketReader.new(payload), 32),
         true <- count <= 256 || {:error, :too_many},
         {:ok, ids, r} <- read_n(r, count, 32),
         {:ok, adds, _r} <- read_n(r, count, 8) do
      {:ok, Enum.zip(ids, adds)}
    end
  end

  defp read_n(r, n, bits) do
    Enum.reduce_while(1..n//1, {:ok, [], r}, fn _, {:ok, acc, r} ->
      case PacketReader.read_bits(r, bits) do
        {:ok, v, r} -> {:cont, {:ok, [v | acc], r}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc, r} -> {:ok, Enum.reverse(acc), r}
      error -> error
    end
  end
end
