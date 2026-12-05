defmodule BezgelorProtocol.Packets.World.ServerStoryTextUnit do
  @moduledoc """
  ServerStoryTextUnit (0x0753): a unit says a line (a LocalizedText row). The client shows it over the unit and
  plays the row's voice (LocalizedText.soundEventId: a boss's `Play_BossVO_*` line), so the server only names
  the text.

  Layout (client unpack 0x140081090):

    * a StoryMessage (0x140080f80): `text_id` uint32 (LocalizedText), `random_text_line_id` uint32, the actor
      count (8 bits) and the actors (the `$(...)` tokens); boss lines have no token: no actors;
    * `unit_id` uint32 (who speaks), two flags (1 bit each) and a float (`range`, metres).

  A recorded line carries flags 0 and 1 and 60.0 (a 138-bit message: 72 + 32 + 2 + 32).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct text_id: 0, random_text_line_id: 0, unit_id: 0, flag_a: false, flag_b: true, range: 60.0

  @impl true
  def opcode, do: :server_story_text_unit

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.text_id, 32)
     |> PacketWriter.write_bits(p.random_text_line_id, 32)
     |> PacketWriter.write_bits(0, 8)
     |> PacketWriter.write_bits(p.unit_id, 32)
     |> PacketWriter.write_bits(if(p.flag_a, do: 1, else: 0), 1)
     |> PacketWriter.write_bits(if(p.flag_b, do: 1, else: 0), 1)
     |> PacketWriter.write_float32_bits(p.range / 1)
     |> PacketWriter.flush_bits()}
  end
end
