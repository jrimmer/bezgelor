defmodule BezgelorWorld.LevelScaling do
  @moduledoc """
  A player's effective level: the level it is scaled down to (rally in a
  lower-level instance, mentoring a lower-level group member).

  The zone keeps it in the player's info as `:effective_level` (absent: not
  scaled). It lasts as long as that info: leaving the zone, a relog or a world
  change ends it. While it is set:

    * the base properties are those of the effective level
      (`BezgelorWorld.Spell.PlayerProperties.for_character/3`);
    * equipped items count at most at the effective level as their power
      level (`BezgelorWorld.ItemProperties.sum/2`; retail clamped rallied gear
      to the bracket's maximum level, patch notes of 2017-03-08);
    * the player's unit carries it as `:combat_level`, which the damage,
      rating and CC formulas read instead of `:level`
      (`BezgelorWorld.Spell.DamageCalculator`, `BezgelorWorld.Spell.CcResilience`);
    * the client is told in Stat 11 (MentorLevel in NexusForever). Checked in
      the client: 10 on a level 50 player gives `GetBasicStats().nEffectiveLevel`
      10, `GetLevel()` 10 and `IsMentoring()` true; 0 clears it.

  The real level stays for everything else: experience, quests, rewards,
  ability and AMP unlocks, portal level checks.
  """

  @doc """
  The level a player plays at: its effective level when scaled, otherwise its
  real level. `info` is the zone's player info (`:character`, `:effective_level`).
  """
  @spec level(map()) :: pos_integer()
  def level(info) do
    real = real_level(info)

    case Map.get(info, :effective_level) do
      level when is_integer(level) and level >= 1 and level < real -> level
      _ -> real
    end
  end

  @doc "The effective level when the player is scaled, otherwise nil."
  @spec effective_level(map()) :: pos_integer() | nil
  def effective_level(info) do
    level = level(info)
    if level < real_level(info), do: level
  end

  @doc """
  The effective level to keep for a request: nil (not scaled) for 0 or a
  level at or above the real one, which scaling can't raise.
  """
  @spec normalize(integer(), pos_integer()) :: pos_integer() | nil
  def normalize(level, real) when is_integer(level) and level >= 1 and level < real, do: level
  def normalize(_level, _real), do: nil

  defp real_level(info), do: max(info |> Map.get(:character, %{}) |> Map.get(:level) || 1, 1)
end
