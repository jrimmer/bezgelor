defmodule BezgelorWorld.Quest.LootAmounts do
  @moduledoc """
  How much of a quest's virtual item one kill gives on a collect step (VirtualCollect, type 32).

  In retail the item fell as loot, often several at once: a Sandwisp Creeper gave 6 of the 60 Spider
  Legs of "Deep-Fry Everything" (7205, GitHub #2763). No client table holds the amounts, and the one
  rule we know for kill steps (`BezgelorWorld.Quest.KillCredit`) does not fit them. So this is a table
  of what recordings show, per objective and creature (`priv/data/quest_loot_amounts.json` of
  `bezgelor_data`, each row with its recording and time). Any other creature or step gives 1.

  The readings, and the quests that still need a recording: docs/design/quest-loot-amounts.md.
  """

  @path Path.expand("../../../../bezgelor_data/priv/data/quest_loot_amounts.json", __DIR__)
  @external_resource @path

  # {objective id, Creature2 id} => {min, max}
  @amounts @path
           |> File.read!()
           |> Jason.decode!()
           |> Map.fetch!("amounts")
           |> Map.new(fn %{"min" => min, "max" => max} = row when min >= 1 and max >= min ->
             {{row["objective_id"], row["creature_id"]}, {min, max}}
           end)

  @doc "The least and the most one kill of `creature_id` gives on objective `objective_id`."
  @spec range(non_neg_integer(), non_neg_integer()) :: {pos_integer(), pos_integer()}
  def range(objective_id, creature_id), do: Map.get(@amounts, {objective_id, creature_id}, {1, 1})

  @doc "What one kill of `creature_id` gives on objective `objective_id`: a roll within `range/2`."
  @spec roll(non_neg_integer(), non_neg_integer()) :: pos_integer()
  def roll(objective_id, creature_id) do
    case range(objective_id, creature_id) do
      {amount, amount} -> amount
      {min, max} -> Enum.random(min..max)
    end
  end
end
