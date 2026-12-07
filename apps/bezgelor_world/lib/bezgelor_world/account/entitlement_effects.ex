defmodule BezgelorWorld.Account.EntitlementEffects do
  @moduledoc """
  What an entitlement does besides being counted: Entitlement.tbl rows name a persistent
  buff (`spell4IdPersistentBuff`) and a title (`characterTitleId`). While a character holds
  such an entitlement (a count above 0, on its account or itself) the buff is on it; the
  zone applies it at world entry (`BezgelorWorld.Zone.EntitlementHooks`).

  Entitlements with a buff: 6 (a test), 9 (2-Step Verification: spell 70391), 22 (the
  Signature status fluff, 84024). The titles are granted where the entitlement is
  (`Account.TwoStepReward` for entitlement 9).

  A buff spell can carry a **RewardPropertyModifier** effect (type 50, `dataBits00` the
  reward property, `dataBits02` the modifier as a float). The 2FA buff's first row adds 0.05
  to the XP property (RewardProperty 1): `xp_bonus/1` sums those, and the zone multiplies
  XP gains by `1 + bonus` (`BezgelorWorld.Zone.PlayerQuests.grant_xp/3`). Its other rows (Prestige
  and Renown, currencies 2 and 5) and the property modifier (PvP XP) are not applied.
  """

  alias BezgelorData.Store
  alias BezgelorDb.Entitlements, as: Db

  @effect_reward_property_modifier 50
  # RewardPropertyType.XP
  @property_xp 1

  @doc "The buff spells a character should carry: from the entitlements it or its account holds."
  @spec persistent_spells(integer(), integer()) :: [non_neg_integer()]
  def persistent_spells(character_id, account_id) do
    held = Map.keys(Map.filter(Db.list_character(character_id), fn {_id, n} -> n > 0 end)) ++
             Map.keys(Map.filter(Db.list_account(account_id), fn {_id, n} -> n > 0 end))

    held
    |> Enum.uniq()
    |> Enum.flat_map(fn id ->
      case Store.get_entitlement(id) do
        {:ok, %{spell4IdPersistentBuff: spell}} when is_integer(spell) and spell > 0 -> [spell]
        _ -> []
      end
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc "The XP bonus (0.05 = +5%) the buff spells give."
  @spec xp_bonus([non_neg_integer()]) :: float()
  def xp_bonus(spells) do
    for spell <- spells,
        effect <- Store.get_spell4_effects(spell),
        Map.get(effect, :effectType, 0) == @effect_reward_property_modifier,
        Map.get(effect, :dataBits00, 0) == @property_xp,
        reduce: 0.0 do
      acc -> acc + float(Map.get(effect, :dataBits02, 0))
    end
  end

  defp float(bits) when is_integer(bits) do
    <<f::float-32>> = <<bits::unsigned-32>>
    f
  end

  @doc "`amount` XP with the bonus: rounded, never lower than the plain amount."
  @spec apply_xp(non_neg_integer(), float()) :: non_neg_integer()
  def apply_xp(amount, bonus) when bonus > 0, do: max(round(amount * (1 + bonus)), amount)
  def apply_xp(amount, _bonus), do: amount
end
