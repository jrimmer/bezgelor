defmodule BezgelorWorld.Spell.CCResilience do
  @moduledoc """
  How long crowd control lasts on a unit: its CC resilience shortens it.

  The client computes the same number for the character sheet (`unit:GetCCDurationModifier()`,
  WildStar64.exe 0x140466000):

      resilience = the rating routine of GameFormula 1274 on property 64 (Rating CC Resilience),
                   capped at the formula's dataint01 (40 %)
      duration   = clamp(property 165 (CC Duration Modifier, default 1.0) - resilience, 0, 1)

  The rating routine is the client's shared one (`DamageCalculator.rating_value/4`). A unit with no
  resilience and the default modifier keeps the full duration.
  """

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.DamageCalculator

  @formula 1274
  @rating_cc_resilience 64
  @cc_duration_modifier 165

  @doc "The fraction (0..1) of a crowd control's duration that `unit` (a Spell.Unit snapshot) suffers."
  @spec duration_factor(map()) :: float()
  def duration_factor(unit) do
    resilience = DamageCalculator.rating_value(@formula, level(unit), property(unit, @rating_cc_resilience), 0.0)
    (property(unit, @cc_duration_modifier) - resilience) |> min(1.0) |> max(0.0)
  rescue
    _ -> 1.0
  end

  @doc "`aura` with its duration scaled by the holder's factor (an aura with no duration is left as it is)."
  @spec scale(map(), map()) :: map()
  def scale(%{duration: d} = aura, unit) when is_integer(d) and d > 0 do
    case duration_factor(unit) do
      f when f < 1.0 -> %{aura | duration: trunc(d * f)}
      _ -> aura
    end
  end

  def scale(aura, _unit), do: aura

  defp property(unit, id) do
    case unit |> Map.get(:properties, %{}) |> Map.fetch(id) do
      {:ok, value} when is_number(value) -> value / 1
      _ -> Store.unit_property_default(id) / 1
    end
  end

  defp level(unit), do: max(Map.get(unit, :level) || 1, 1)
end
