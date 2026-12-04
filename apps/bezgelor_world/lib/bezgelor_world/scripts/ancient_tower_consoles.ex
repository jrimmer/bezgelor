defmodule BezgelorWorld.Scripts.AncientTowerConsoles do
  @moduledoc """
  The three Tower Control Panels of the Northern Wilds' Ancient Tower (Creature2 11181, 11188,
  11189, the consoles that hold the crystals of quest "Empowered Tower"), for a Scientist: each
  scan gives a hint about the locked door of Exo-Lab 729 and ticks a row of achievement 3362
  "Tower Control Panels" ("Scan three control panels", three checklist rows, bits 0-2, that no
  table ties to an object). Its last row opens the lab's entrance (`Scripts.ExoLab729Entrance`).

  A walkthrough video of the zone's Scientist missions shows the scans and their hints, the
  texts 460149, 460150 and 460151 ("... part of the locking mechanism of a portal system", "...
  the portal it controls is not inside the tower", "... the cables outside the tower lead to the
  locked portal"), said in the chat by the Scientist Scanbot (115679). The consoles are lore
  targets (`Path.LoreScans`, scan info 506); this script hears their scan
  (`on_activate(player, unit, :scan, ctx)`).

  Designed (docs/design/designed-values.md, "Exo-Lab 729"): which hint and which row go with which
  console (the order of the creatures: the centre one, 11181, then 11188, then 11189); the line is
  sent with no unit id, the client drops a line whose unit is not a speaker it knows.
  """
  use BezgelorWorld.Script, creature: [11_181, 11_188, 11_189]

  alias BezgelorProtocol.Packets.World.Chat.ServerChat

  @consoles [11_181, 11_188, 11_189]
  @hints [460_149, 460_150, 460_151]
  @achievement 3362
  @scanbot_name 115_679
  @npc_say 20

  @doc "The consoles, in the order of their rows (bits 0, 1, 2) and hints."
  def consoles, do: @consoles

  @doc "The hint of each console (LocalizedText ids)."
  def hints, do: @hints

  @doc "The checklist achievement the scans tick."
  def achievement, do: @achievement

  @impl true
  def on_activate(%{guid: player}, %{creature_id: cid}, :scan, _ctx) when cid in @consoles do
    index = Enum.find_index(@consoles, &(&1 == cid))
    [{:award, player, @achievement, index}, {:packet, player, hint(index)}]
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  @doc "The Scientist Scanbot's line for console `index`."
  def hint(index) do
    %ServerChat{
      channel_type: @npc_say,
      from_name: text(@scanbot_name) || "Scientist Scanbot",
      text: text(Enum.at(@hints, index)) || "",
      unit_id: 0
    }
  end

  defp text(id) do
    case BezgelorData.get_text(id) do
      {:ok, text} -> text
      _ -> nil
    end
  end
end
