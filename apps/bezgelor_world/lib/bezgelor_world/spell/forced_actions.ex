defmodule BezgelorWorld.Spell.ForcedActions do
  @moduledoc """
  ForcedAction (Spell4Effects type 24): an aura that forces the combat result of attacks. Its columns, tied to
  the client's CodeEnumCombatResult (Avoid 0, Critical 1, Hit 2):

    * `dataBits00` the result: 0 Avoid ("100% to Deflect the next direct attack", Like the Wind, Dirty
      Tricks), 1 Critical (Relentless, Savagery, Uplift's heal), 2 Hit (Bullseye: "Increases Hit Chance");
    * `dataBits03` the chance, a float (0.04 to 1.0);
    * `dataBits02` whose attacks: 0 the holder's, 1 the ones made against the holder (Rewind, Force of Will);
    * `dataBits01` how many attacks (1 to 10; -1 or 999 every attack while it lasts);
    * `dataBits04` 2: direct attacks only ("your next direct attack"), not damage over time.

  The older rows hold the integer 1 in `dataBits03` and count the result from 1: 1 miss (Counterstrike,
  "Predict: Fumble", "Suit Dodge"), 2 critical ("Your next attack has 100% chance to crit"), 3 hit
  (Deadeye!: "Your next Shot has a 100% chance to hit"); their chance is 1.

  A row for 1 to 10 attacks is put on with that many stacks (`Spell.AuraEffects`); each attack it acts on
  takes one (`consume`), the last one removes it.
  """

  alias BezgelorData.Store

  @type_forced_action 24
  @direct_only 2

  @type forced :: %{result: 0..2, holder: term(), spell4_id: non_neg_integer(), consume: boolean()}

  @doc """
  The result forced on an attack from `attacker` on `victim`, or nil: the attacker's own rows, then the
  victim's rows on attacks against it. `periodic` is true for a damage-over-time tick.
  """
  @spec pick(map(), map(), (integer(), integer() -> integer()), boolean()) :: forced() | nil
  def pick(attacker, victim, random, periodic \\ false) do
    (candidates(attacker, 0, periodic) ++ candidates(victim, 1, periodic))
    |> Enum.find_value(fn {forced, chance} -> if random.(1, 10_000) <= chance * 10_000, do: forced end)
  end

  defp candidates(unit, whose, periodic) do
    for spell4_id <- Enum.uniq(Map.get(unit, :auras) || []),
        effect <- Store.get_spell4_effects(spell4_id),
        Map.get(effect, :effectType) == @type_forced_action,
        (Map.get(effect, :dataBits02) || 0) == whose,
        not (periodic and Map.get(effect, :dataBits04) == @direct_only),
        {result, chance} = reading(effect),
        result in 0..2 do
      {%{result: result, holder: Map.get(unit, :guid), spell4_id: spell4_id, consume: Map.get(effect, :dataBits01) in 1..10},
       chance}
    end
  end

  # Older rows: dataBits03 the integer 1, the result counted from 1. Newer rows: dataBits03 a float chance.
  defp reading(effect) do
    d0 = Map.get(effect, :dataBits00) || 0

    case Map.get(effect, :dataBits03) || 0 do
      1 -> {d0 - 1, 1.0}
      bits when is_integer(bits) and bits > 1 -> {d0, float(bits)}
      bits when is_float(bits) -> {d0, bits}
      _ -> {d0, 0.0}
    end
  end

  defp float(bits) do
    <<f::float-little-32>> = <<bits::little-32>>
    f
  end
end
