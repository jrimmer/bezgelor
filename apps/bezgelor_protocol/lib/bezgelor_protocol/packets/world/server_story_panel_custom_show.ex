defmodule BezgelorProtocol.Packets.World.ServerStoryPanelCustomShow do
  @moduledoc """
  ServerStoryPanelCustomShow (0x075B): a story panel (the framed text box in the middle of the
  screen) with its text and look given in the message rather than read from a StoryPanel row.

  Layout (docs/community/protocol/families/quests-story.md, from the client's parser): a
  StoryMessage (`text_id` uint32, a LocalizedText id, as in `ServerStoryTextCommunicator`;
  `random_text_line_id` uint32; the actor count, 8 bits, and no actors here), then
  `sound_event_id` uint32, `panel_type` uint32 (StoryPanel.windowTypeId), `duration_ms` uint32 and
  `style` uint32 (StoryPanel.storyPanelStyleEnum). `from_story_panel/1` fills them from a StoryPanel
  row's values.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct text_id: 0,
            random_text_line_id: 0,
            sound_event_id: 0,
            panel_type: 1,
            duration_ms: 8_000,
            style: 0

  @impl true
  def opcode, do: :server_story_panel_custom_show

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.text_id, 32)
     |> PacketWriter.write_bits(p.random_text_line_id, 32)
     |> PacketWriter.write_bits(0, 8)
     |> PacketWriter.write_bits(p.sound_event_id, 32)
     |> PacketWriter.write_bits(p.panel_type, 32)
     |> PacketWriter.write_bits(p.duration_ms, 32)
     |> PacketWriter.write_bits(p.style, 32)}
  end
end
