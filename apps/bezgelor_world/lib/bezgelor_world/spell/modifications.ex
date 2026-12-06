defmodule BezgelorWorld.Spell.Modifications do
  @moduledoc """
  ModifySpell (Spell4Effects type 55): while a unit is under a spell with such a row, the spells the row names
  are changed for it. The row names its spells by `dataBits00` (a Spell4Base: its tiers) or, when that is 0,
  `dataBits01` (a Spell4Group). What changes is in Spell4Modification, by `spell4EffectsId`:

    * `modificationParameterEnum`: 0 cast time, 2 maximum range ("Improved Range - Impact and Barrage":
      +5 m), 3 cooldown, 8 the first cost (innateCost0), 9 the second cost (innateCost1: x 0.95 on Flash,
      whose second cost is its 80 focus), 11 channel length (+750 / +3000 ms), 12 channel pulse (-250 ms),
      13 the threat multiplier. 5 and 6 (Fusion Probe: x 0 on five bolts, all with a missileSpeed) are most
      likely missile speed and minimum missile speed: missiles fly at once here, nothing to change. 17 belongs
      to a spell that is not in Spell4;
    * `modificationTypeEnum`: 0 value x `data00` + `data01`, 1 value x `data00`, 2 the value becomes `data00`;
    * `data02` is a ceiling when `data03` is 0;
    * rows apply in `priority` order, the result never under 0.

  Pyrokinetic Flame (castTime 1250) under 78231 (cast time x 1.0 - 1250) goes off at once; "Nano Field - T4
  Free Cost" takes 20 off Nano Field's cost; Running on Empty sets cooldowns to 5000 ms.
  """

  alias BezgelorData.Store

  @modify_spell 55
  @add_spell_effect 58
  @cast_time 0
  @range 2
  @cooldown 3
  @cost 8
  @channel_max_time 11
  @channel_pulse_time 12
  @threat 13

  # The Spell4 fields a cast reads, by parameter.
  @fields [
    {:cast_time, @cast_time},
    {:max_range, @range},
    {:channel_max_time, @channel_max_time},
    {:channel_pulse_time, @channel_pulse_time}
  ]

  @doc """
  Spell4 `spell4` (a map with `:id`, `:base_spell_id`) with the cast time, range and channel times `unit`'s
  auras give it. A field the spell does not set (absent or 0) stays as it is.
  """
  @spec apply(map(), map()) :: map()
  def apply(spell4, unit) do
    Enum.reduce(@fields, spell4, fn {field, parameter}, acc ->
      case Map.get(acc, field) do
        v when is_number(v) and v > 0 -> Map.put(acc, field, modified(parameter, v, spell4, unit))
        _ -> acc
      end
    end)
  end

  @doc """
  AddSpellEffect (Spell4Effects type 58): while `unit` is under such a row, its spells of Spell4Base
  `dataBits00` run the extra effect row `dataBits02` too ("Elementalist Talent 23": Lightning Strike 2829
  gets 16411 and 16412, CCStateSet rows of 10 s, "now stuns targets that are shocked"). The client has no
  case for the type: the server added the rows.
  """
  @spec added_effects(map(), map()) :: [map()]
  def added_effects(spell4, unit) do
    base = Map.get(spell4, :base_spell_id)

    for aura <- Enum.uniq(Map.get(unit, :auras) || []),
        row <- Store.get_spell4_effects(aura),
        Map.get(row, :effectType) == @add_spell_effect,
        base != nil and Map.get(row, :dataBits00) == base,
        {:ok, added} <- [Store.get(:spell4_effects, Map.get(row, :dataBits02, 0))],
        do: added
  end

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
    |> cap(Map.get(row, :data02, 0) || 0, Map.get(row, :data03, 0) || 0)
  end

  # data02 with data03 0 is a ceiling: every such row raises the value (x 1.25 to at most 500, +750 to at
  # most 100000). With data03 1 the rows lower it and data02 reads no consistent way (x 0.5 with 100000),
  # so it is left out.
  defp cap(v, ceiling, flag) when ceiling > 0 and flag == 0, do: min(v, ceiling)
  defp cap(v, _ceiling, _flag), do: v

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
