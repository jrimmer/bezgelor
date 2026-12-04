defmodule BezgelorWorld.PrimalMatrix.Welcome do
  @moduledoc """
  "The Primal Matrix" (Quest2 10604, and 10605 for the Exiles), given by Drusera in the capitals: she
  gives the character "some primal essences" so that it can take the matrix's starting node at once,
  which the quest asks for (objective type 48). The quest is offered under 5000 Crimson Essence
  (Prerequisite 44322) and the starting node costs 5000 Crimson: accepting it brings the character's
  Crimson Essence (CurrencyType 11) up to 5000. The amount given is designed
  (docs/design/designed-values.md, Primal Matrix).
  """

  alias BezgelorDb.Inventory
  alias BezgelorProtocol.Packets.World.ServerCombatReward

  require Logger

  @quests [10604, 10605]
  @crimson 11
  @starting_node_cost 5000

  @doc "The packets for accepting quest `quest_id` (none unless it is one of Drusera's)."
  @spec accepted(integer() | nil, non_neg_integer()) :: [struct()]
  def accepted(character_id, quest_id) when quest_id in @quests and is_integer(character_id) do
    field = Inventory.currency_field(@crimson)
    missing = @starting_node_cost - Inventory.get_currency(character_id, field)

    if missing > 0 do
      {:ok, row} = Inventory.modify_currency(character_id, field, missing)
      Logger.info("[PrimalMatrix] character #{character_id} got #{missing} Crimson Essence from Drusera")
      [ServerCombatReward.currency(@crimson, Map.get(row, field))]
    else
      []
    end
  rescue
    error ->
      Logger.error("[PrimalMatrix] Drusera's essences not given: #{Exception.message(error)}")
      []
  end

  def accepted(_character_id, _quest_id), do: []
end
