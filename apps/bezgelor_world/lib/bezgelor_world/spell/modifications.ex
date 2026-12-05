defmodule BezgelorWorld.Spell.Modifications do
  @moduledoc """
  ModifySpell (Spell4Effects type 55): while a unit is under a spell with such a row, the spells the row names
  are changed for it. The row names its spells by `dataBits00` (a Spell4Base: its tiers) or, when that is 0,
  `dataBits01` (a Spell4Group). What changes is in Spell4Modification, by `spell4EffectsId`:

    * `modificationParameterEnum`: 0 cast time, 2 maximum range ("Improved Range - Impact and Barrage":
      +5 m), 3 cooldown, 8 the first cost (innateCost0), 9 the second cost (innateCost1), 13 the threat
      multiplier (the others are not applied: 11 and 12 belong to rows whose effect no longer exists, 5, 6
      and 17 to one spell each);
    * `modificationTypeEnum`: 0 value x `data00` + `data01`, 1 value x `data00`, 2 the value becomes `data00`;
    * rows apply in `priority` order, the result never under 0.

  Pyrokinetic Flame (castTime 1250) under 78231 (cast time x 1.0 - 1250) goes off at once; "Nano Field - T4
  Free Cost" takes 20 off Nano Field's cost; Running on Empty sets cooldowns to 5000 ms.
  """

  alias BezgelorData.Store

  @modify_spell 55
  @cast_time 0
  @range 2
  @cooldown 3
  @cost 8
  @threat 13

  @doc "Spell4 `spell4` (a map with `:id`, `:base_spell_id`, `:cast_time`) with the cast time `unit`'s auras give it."
  @spec apply_cast_time(map(), map()) :: map()
  def apply_cast_time(%{cast_time: ms} = spell4, unit) when is_integer(ms),
    do: %{spell4 | cast_time: modified(@cast_time, ms, spell4, unit)}

  def apply_cast_time(spell4, _unit), do: spell4

  @doc "Spell4 `spell4` with the maximum range (`:max_range`, metres) `unit`'s auras give it."
  @spec apply_range(map(), map()) :: map()
  def apply_range(%{max_range: m} = spell4, unit) when is_number(m) and m > 0,
    do: %{spell4 | max_range: modified(@range, m * 1.0, spell4, unit)}

  def apply_range(spell4, _unit), do: spell4

  @doc "A cooldown in ms of `spell4` for `unit`, with its ModifySpell changes."
  @spec cooldown(non_neg_integer(), map(), map()) :: non_neg_integer()
  def cooldown(ms, spell4, unit), do: modified(@cooldown, ms, spell4, unit)

  @doc "Cost `slot` (0 or 1, innateCost0 / innateCost1) of `spell4` for `unit`, with its ModifySpell changes."
  @spec cost(number(), 0 | 1, map(), map()) :: number()
  def cost(amount, slot, spell4, unit), do: modified(@cost + slot, amount, spell4, unit)

  @doc "The threat multiplier of effect row `effect` for `unit` (its `threatMultiplier`, changed by ModifySpell)."
  @spec threat_multiplier(map(), map()) :: float()
  def threat_multiplier(effect, unit) do
    base = (Map.get(effect, :threatMultiplier, 1.0) || 1.0) * 1.0

    case Store.get(:spells, Map.get(effect, :spellId, 0)) do
      {:ok, spell4} -> modified(@threat, base, spell4, unit)
      _ -> base
    end
  end

  @doc "`value` of parameter `parameter` for `spell4`, changed by the ModifySpell rows `unit` is under."
  @spec modified(non_neg_integer(), number(), map(), map()) :: number()
  def modified(parameter, value, spell4, unit) do
    unit
    |> rows_for(spell4)
    |> Enum.filter(&(Map.get(&1, :modificationParameterEnum, 0) == parameter))
    |> Enum.sort_by(&(Map.get(&1, :priority, 0) || 0))
    |> Enum.reduce(value, &change/2)
    |> then(fn v -> if is_integer(value), do: max(round(v), 0), else: max(v, 0) end)
  end

  defp change(row, v) do
    d0 = Map.get(row, :data00, 0) || 0
    d1 = Map.get(row, :data01, 0) || 0

    case Map.get(row, :modificationTypeEnum, 0) do
      0 -> v * d0 + d1
      1 -> v * d0
      2 -> d0
      _ -> v
    end
  end

  # The Spell4Modification rows of every ModifySpell row of the unit's auras that names `spell4`.
  defp rows_for(unit, spell4) do
    for aura <- Enum.uniq(Map.get(unit, :auras) || []),
        effect <- Store.get_spell4_effects(aura),
        Map.get(effect, :effectType) == @modify_spell,
        names?(effect, spell4),
        row <- Store.list(:spell4_modifications),
        Map.get(row, :spell4EffectsId) == effect.id,
        do: row
  end

  defp names?(effect, spell4) do
    case {Map.get(effect, :dataBits00, 0) || 0, Map.get(effect, :dataBits01, 0) || 0} do
      {0, 0} -> false
      {0, group} -> group in Store.get_spell4_groups(Map.get(spell4, :id))
      {base, _} -> base == Map.get(spell4, :base_spell_id)
    end
  end
end
