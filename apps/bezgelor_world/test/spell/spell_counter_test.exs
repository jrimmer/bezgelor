defmodule BezgelorWorld.Spell.SpellCounterTest do
  @moduledoc """
  SpellCounter (Spell4Effects 2, 200 rows: "[Neutralizer] ... - Counterspell", "[Nuker] ...") did
  nothing, so a creature's counterspell let the player's cast go on. It now stops the target's cast,
  as an interrupting crowd control does (`{:interrupt_cast, guid}`, `Spell.AuraEffects`).
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.{Caster, EffectCoverage}

  # [Neutralizer] Ravenok - Counterspell
  @counterspell 4836

  defp unit(guid, type, alive? \\ true) do
    %{
      guid: guid,
      type: type,
      faction: 167,
      level: 12,
      health: 1000,
      max_health: 1000,
      alive?: alive?,
      position: {0.0, 0.0, 0.0},
      vitals: %{},
      auras: [],
      spells: %{}
    }
  end

  defp run(target) do
    effect = @counterspell |> Store.get_spell4_effects() |> Enum.find(&(&1.effectType == 2))
    assert EffectCoverage.outcome(effect) == :handled
    t = %{flags: Map.get(effect, :targetFlags, 0), unit: target, effects: []}

    {_targets, actions, _proxies} =
      Caster.run_effect(
        effect,
        %{id: @counterspell, duration: 0},
        unit(1, :creature),
        {[t], [], []},
        %{effect_id: fn -> 1 end, random: fn low, _high -> low end},
        %{}
      )

    actions
  end

  test "a counterspell stops the cast of the unit it hits" do
    assert {:interrupt_cast, 2} in run(unit(2, :player))
  end

  test "a dead unit is not countered" do
    refute Enum.any?(run(unit(2, :player, false)), &match?({:interrupt_cast, _}, &1))
  end
end
