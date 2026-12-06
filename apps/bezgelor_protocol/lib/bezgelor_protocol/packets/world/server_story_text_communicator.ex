defmodule BezgelorProtocol.Packets.World.ServerStoryTextCommunicator do
  @moduledoc """
  ServerStoryTextCommunicator (0x073A): a line of text in the communicator
  window (the "talking head": the speaker's portrait beside the text,
  CommDisplay.lua), for lines that are not CommunicatorMessages rows
  (NexusForever `StoryBuilder.SendServerStoryTextCommunicator`).

  Layout (client unpack 0x1400811a0, NexusForever's model):

    * a StoryMessage (client 0x140080f80): `msg_id` uint32 (a LocalizedText
      id), `random_text_line_id` uint32, the actor count (8 bits) and the
      actors (NexusForever `StoryMessage`; the token actors fill `$(...)` in
      the text). This module writes lines without tokens: no actors.
    * `creature_id` 18 bits (Creature2: whose portrait), `duration_ms` uint32,
      `portrait_placement` 2 bits, `overlay` 2 bits, `background` 3 bits
      (CommunicatorMessages' enums: placement 0 left / 1 right; overlay 0
      default, 1 light static, 2 heavy static; background 0 default, 1 Exiles,
      2 Dominion, ...).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @type t :: %__MODULE__{}

  defstruct text_id: 0,
            random_text_line_id: 0,
            creature_id: 0,
            duration_ms: 10_000,
            portrait_placement: 0,
            communicator_kind: 2,
            overlay: 0,
            background: 0

  @impl true
  def opcode, do: :server_story_text_communicator

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.text_id, 32)
     |> PacketWriter.write_bits(p.random_text_line_id, 32)
     |> PacketWriter.write_bits(p.communicator_kind, 8)
     |> PacketWriter.write_bits(p.creature_id, 18)
     |> PacketWriter.write_bits(p.duration_ms, 32)
     |> PacketWriter.write_bits(p.portrait_placement, 2)
     |> PacketWriter.write_bits(p.overlay, 2)
     |> PacketWriter.write_bits(p.background, 3)}
  end
end
