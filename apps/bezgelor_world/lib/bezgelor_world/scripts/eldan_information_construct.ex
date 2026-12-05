defmodule BezgelorWorld.Scripts.EldanInformationConstruct do
  @moduledoc """
  The Eldan Information Construct of Exo-Lab 71, the Arboretum (Everstar Grove, world 990,
  Creature2 25040): a Scientist's scanbot scans it (a lore target, `BezgelorWorld.Path.LoreScans`;
  no mission of the zone names it) and the Caretaker reads the lab's progress report in the chat.
  The scan also awards achievements 5459 and 5361 (`Progress.ScriptedAwards.for_scan/2`).

  The report (a walkthrough video of the zone's Scientist missions, where it is read in the chat
  log, and the client's texts): "Loading Caretaker Interface... Accessing Project Files..."
  (LocalizedText 611453), "Exo-Lab 71: Progress report" (539525), then 539527, 539528, 539529 and
  539533 on Progenitor Ohmna and the lab's plant sentience experiment, each an NPC Say line of
  "The Caretaker" (LocalizedText 199040, the Caretaker's name in Creature2). All but the first
  open with a `$(self.visual=N)` tag, a gesture of the speaker (visual effects 17001 to 17006):
  the client prints such a tag as text in a chat line, so it is taken out and the gesture is not
  played. The pauses between lines are the lengths of those gestures (4.667, 1.666, 2.5 and 4 s),
  the first one 2 s.

  The lines go to the scanning player only (NPCSay, ChatChannelType 20, from the construct). A
  second scan while the report runs does not start it again.

  Not done, for want of evidence: the small green hologram of the Caretaker that appears over the
  construct (the video), whose creature the client data does not name; the Caretaker hologram of
  Algoroc's Exo-Lab (23584) is shown only to players with objective 4853 of that zone
  (`prerequisiteIdVisibility` 7838). The constructs of the other Exo-Labs (the same creature in most
  worlds) each have a report of their own and are not lore targets yet.

  Designed (docs/design/designed-values.md, "The Eldan Information Construct of Exo-Lab 71").
  Logs `[InfoConstruct]`.
  """
  use BezgelorWorld.Script, creature: [25_040]

  require Logger

  alias BezgelorProtocol.Packets.World.Chat.ServerChat
  alias BezgelorWorld.Script.Context

  # Everstar Grove
  @world 990
  # ChatChannelType NPCSay
  @npc_say 20
  # Creature2 23584's name: "The Caretaker"
  @caretaker_name 199_040
  @default_name "The Caretaker"

  # {LocalizedText id, ms before the next line}
  @report [
    {611_453, 2_000},
    {539_525, 1_666},
    {539_527, 4_667},
    {539_528, 4_667},
    {539_529, 2_500},
    {539_533, 4_000}
  ]

  @doc "The Exo-Lab 71 report: `[{text_id, ms before the next line}]`."
  def report, do: @report

  @doc "A report line as the chat shows it: the `$(...)` gesture tags taken out."
  @spec line_text(String.t()) :: String.t()
  def line_text(text), do: text |> String.replace(~r/\$\([^)]*\)/, "") |> String.trim()

  @impl true
  def on_load(_ctx), do: {[], %{reading: MapSet.new()}}

  @impl true
  def on_activate(%{guid: player}, _unit, :scan, ctx) do
    s = Context.state(ctx)

    cond do
      elem(Context.zone(ctx), 0) != @world ->
        :ok

      MapSet.member?(s.reading, player) ->
        :ok

      true ->
        Logger.info(
          "[InfoConstruct] #{player} scanned the Exo-Lab 71 construct: the report starts"
        )

        {[{:timer, {:line, player}, 0, 0}], %{s | reading: MapSet.put(s.reading, player)}}
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @impl true
  def on_timer({:line, player}, index, ctx) do
    s = Context.state(ctx)

    case Enum.at(@report, index) do
      {text_id, pause} ->
        line = say(text_id, ctx)

        next =
          if index + 1 < length(@report),
            do: [{:timer, {:line, player}, pause, index + 1}],
            else: []

        done = if next == [], do: MapSet.delete(s.reading, player), else: s.reading
        {[{:packet, player, line} | next], %{s | reading: done}}

      nil ->
        {[], %{s | reading: MapSet.delete(s.reading, player)}}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  defp say(text_id, ctx) do
    %ServerChat{
      channel_type: @npc_say,
      from_name: text(@caretaker_name) || @default_name,
      text: line_text(text(text_id) || ""),
      unit_id: owner_guid(ctx)
    }
  end

  defp owner_guid(ctx) do
    case Context.owner(ctx) do
      %{guid: guid} -> guid
      _ -> 0
    end
  end

  defp text(id) do
    case BezgelorData.get_text(id) do
      {:ok, text} -> text
      _ -> nil
    end
  end
end
