defmodule BezgelorWorld.Spell.PersonalMods do
  @moduledoc """
  PersonalDmgHealMod (Spell4Effects type 151): an aura that changes the damage or healing between the unit
  under it and the one who put it there, and no one else. `dataBits02` is the multiplier (a float),
  `dataBits00` what it scales:

    * 3, 4, 5: damage of type 0, 1, 2 (physical, tech, magic) the unit under the aura deals to its caster
      ("Weaken: Reduces damage dealt to you by 20%", Unsteady Miasma, x 0.8);
    * 6, 7, 8: damage of type 0, 1, 2 the caster deals to the unit under the aura ("increasing all damage
      you deal to that target by 20%", Analyze Weakness, x 1.2);
    * 12: healing the caster gives the unit under the aura (Fusion Probe, x 1.2).

  Each spell carries one row per damage type (3/4/5 or 6/7/8). `dataBits01` (1 or 2) follows the direction
  and is not read. 9 and 13 belong to two test spells only.
  """

  alias BezgelorData.Store

  @type_personal 151
  @dealt_to_caster 3
  @taken_from_caster 6
  @healing_from_caster 12

  @doc "The multiplier on damage of `damage_type` (0, 1 or 2) from `attacker` to `victim`."
  @spec damage(map(), map(), integer()) :: float()
  def damage(attacker, victim, damage_type) when damage_type in 0..2 do
    product(victim, attacker, @taken_from_caster + damage_type) *
      product(attacker, victim, @dealt_to_caster + damage_type)
  end

  def damage(_attacker, _victim, _damage_type), do: 1.0

  @doc "The multiplier on healing from `caster` to `target`."
  @spec healing(map(), map()) :: float()
  def healing(caster, target), do: product(target, caster, @healing_from_caster)

  # The multipliers of the type-151 rows with `dataBits00` `kind` on the auras `holder` got from `caster`.
  defp product(holder, caster, kind) do
    guid = Map.get(caster, :guid)

    for {spell4_id, ^guid} <- Map.get(holder, :aura_casters) || [],
        guid != nil,
        effect <- Store.get_spell4_effects(spell4_id),
        Map.get(effect, :effectType) == @type_personal,
        Map.get(effect, :dataBits00) == kind,
        reduce: 1.0 do
      acc -> acc * float(Map.get(effect, :dataBits02, 0))
    end
  end

  defp float(bits) when is_integer(bits) and bits > 0 do
    <<f::float-little-32>> = <<bits::little-32>>
    f
  end

  defp float(bits) when is_float(bits), do: bits
  defp float(_), do: 1.0
end
