defmodule BezgelorWorld.Zone.Discoveries do
  @moduledoc """
  Discoveries: the glinting "Discovery - Tier N - Indicator" units of the open world (Creature2
  11254 Tier 1, 11255 Tier 2, 11256 Tier 3, 11257 Tier 4; about 250 captured). Uncovering one
  ("Uncovering Discovery", Spell4 7105, or "Uncovering Tier 2 Discovery", 83956, a 2 s cast) now
  turns up a chest with loot. Production report 12 (bez-wb66): "Interacting with a discovery does
  nothing".

  The activate spells only Activate, modify path XP (PathXpModify, under prerequisite 35845: an
  Explorer), play a 30 s Fluff and, for Tier 2, despawn the indicator 6 s later; nothing in them
  summons a chest, and the chest units (Northern Wilds' Discovery Chest nodes 15847-15849, the
  Generic Discovery Chest 18021) have no captured spawn, so retail placed the chest server-side.

  Designed (docs/design/designed-values.md, Loot, "Discoveries"; a guess at the retail rules):

    * the Generic Discovery Chest (18021) appears at the indicator for `chest_ms/0` (2 minutes),
      and the uncovering player's loot is dropped at it as a creature's is (`Zone.Loot.harvested/4`),
      rolled as a solo Challenger humanoid of the player's level for Tier 1 and a solo Superior for
      Tiers 2 to 4 (`profile/2`);
    * an Explorer also gets path XP, `path_xp/1` by tier (the PathXpModify of the spell has no
      amount the server can read);
    * a player uncovers an indicator once until it respawns (Tier 2 despawns itself; Tiers 1 and 4
      stay, so the player's uncovered set guards them).

  Logs `[Discovery]`.
  """

  require Logger

  alias BezgelorWorld.Loot.{Config, Profile, Roller}

  @indicators %{11_254 => 1, 11_255 => 2, 11_256 => 3, 11_257 => 4}
  @chest 18_021
  @chest_ms 120_000
  @explorer 3
  @path_xp %{1 => 100, 2 => 200, 3 => 300, 4 => 400}
  # Creature2Difficulty: 4 is a solo Challenger, 5 a solo Superior (`Profile.rank_group/1`).
  @challenger 4
  @superior 5

  @doc "The tier of a discovery indicator (Creature2 id), or nil."
  @spec tier(non_neg_integer()) :: 1..4 | nil
  def tier(creature_id), do: Map.get(@indicators, creature_id)

  @doc "The chest's Creature2 id."
  def chest, do: @chest

  @doc "How long the chest stays (ms)."
  def chest_ms, do: @chest_ms

  @doc "Path XP an Explorer gets for uncovering a discovery of `tier`."
  def path_xp(tier), do: Map.get(@path_xp, tier, 0)

  @doc "Is `path` (a character's active path) the Explorer?"
  def explorer?(path), do: path == @explorer

  @doc "The loot profile of a tier's chest for a player of `level`."
  @spec profile(1..4, pos_integer()) :: Profile.t()
  def profile(tier, level) do
    difficulty = if tier == 1, do: @challenger, else: @superior
    {rank, group} = Profile.rank_group(difficulty)
    weight = Profile.weight(difficulty)

    %Profile{
      creature_id: @chest,
      name: "Discovery Chest",
      level: max(level || 1, 1),
      difficulty_id: difficulty,
      rank: rank,
      group: group,
      tier: Profile.tier(rank, group),
      weight: weight,
      family: "humanoid",
      body: "humanoid"
    }
  end

  @doc "The chest's drops for a player of `level` and `class`."
  @spec roll(1..4, pos_integer(), non_neg_integer() | nil) :: [map()]
  def roll(tier, level, class) do
    Roller.roll(profile(tier, level), config: Config.get(), classes: List.wrap(class))
  end
end
