defmodule BezgelorProtocol.Packets.World.ServerPlayedResponse do
  @moduledoc """
  ServerPlayedResponse (0x0694): the answer to `/played` (ClientPlayedRequest).

  `created_at` uint64 (the character's creation, a Windows FILETIME: 100 ns
  steps since 1601), then in seconds: `session` uint32 (this session),
  `total` uint32 (all time) and `level` uint32 (at the current level).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  # Seconds from 1601-01-01 to 1970-01-01.
  @filetime_epoch 11_644_473_600

  defstruct created_at: 0, session: 0, total: 0, level: 0

  @impl true
  def opcode, do: :server_played_response

  @doc "A FILETIME for a DateTime (0 for nil)."
  def filetime(%DateTime{} = at), do: (DateTime.to_unix(at) + @filetime_epoch) * 10_000_000
  def filetime(%NaiveDateTime{} = at), do: at |> DateTime.from_naive!("Etc/UTC") |> filetime()
  def filetime(_), do: 0

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint64(p.created_at)
     |> PacketWriter.write_uint32(p.session)
     |> PacketWriter.write_uint32(p.total)
     |> PacketWriter.write_uint32(p.level)}
  end
end
