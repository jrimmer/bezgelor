defmodule BezgelorWorld.Spell.DesignedLinks do
  @moduledoc """
  Spells an ability casts that no client table links to, restored from the
  ability's own tooltip. Carbine's server cast these from data the client
  never had; each entry names its evidence.

    * Pulse Blast (Spell4Base 26468, Engineer, level 1): its tooltip says it
      generates `$(eff=95337.data02rawint)` Volatility, an effect of
      "[Hidden] Engineer - Add 15 Volatility" (Spell4 42148: VitalModifier +15
      to Resource1, only in combat), which nothing references. Without it an
      Engineer's level 1 builder builds nothing and Electrocute (8 Volatility a
      pulse) can't be cast. Cast on the caster when the last of the blast's
      three hits executes (its damage spell, Spell4Base 22522, which only
      Pulse Blast casts): an Engineer is in combat from the blast's hit on
      (`Spell.Caster`), so the first blast at a creature builds too. Cast when
      Pulse Blast's own last phase executed, before its damage spell had hit
      anything, it built nothing until the zone had put the Engineer in combat.

    * Volatile Injection (Spell4Base 25951, Engineer, level 5): its tooltip
      says "Generate `$(eff=95324.data01rawint)` Volatility every
      `$(eff=204468.tickTimeMS)`s for `$(eff=204468.durationMS)`s"; 204468 is
      the periodic Proxy of "Volatile Injection - Volatility Gain" (Spell4
      78061: +5 Volatility, Spell4 42145, every 1 s for 10 s), which nothing
      references. Cast on the caster when Volatile Injection executes.

  Found by checking every level 1-6 ability's tooltip references against the
  spells its effects and thresholds reach (2026-10-10).

  Crafted food casts the buff its tooltip promises after eating when the meal's
  channel ends (`BezgelorWorld.Spell.FoodBuffs`, links derived by
  `tools/food_buffs.py`).
  """

  alias BezgelorWorld.Spell.FoodBuffs

  @links %{
    22522 => [42148],
    25951 => [78061]
  }

  @doc "Spell4 ids to cast on the caster when a Spell4Base's cast finishes executing."
  @spec on_finish(map()) :: [non_neg_integer()]
  def on_finish(spell4) when is_map(spell4) do
    Map.get(@links, Map.get(spell4, :base_spell_id), []) ++ food(spell4)
  end

  def on_finish(_spell4), do: []

  defp food(%{id: id}) when is_integer(id), do: List.wrap(FoodBuffs.buff(id))
  defp food(_spell4), do: []
end
