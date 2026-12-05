defmodule BezgelorWorld.ItemPropertiesTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.ItemProperties

  # A level-2 Warrior starter kit (the dev Tester's gear): five armor pieces
  # (family 1), a two-handed sword (family 2) and a shield (family 15).
  @chest 81359
  @sword 81346
  @shield 8534

  test "armor gives max health, armor and a little assault rating" do
    props = ItemProperties.properties(@chest)
    assert_in_delta props[7], 150.0, 1.0e-6
    assert_in_delta props[42], 62.5, 1.0e-6
    assert_in_delta props[35], 8.91, 1.0e-6
  end

  test "weapons give assault and support rating split by the item's support power" do
    props = ItemProperties.properties(@sword)
    assert_in_delta props[35], 165.391875, 1.0e-4
    assert_in_delta props[36], 55.130625, 1.0e-4
    refute Map.has_key?(props, 42)
  end

  test "shields give shield capacity, mitigation, regen and reboot time" do
    props = ItemProperties.properties(@shield)
    assert_in_delta props[41], 450.0, 1.0e-6
    assert_in_delta props[175], 0.625, 1.0e-6
    assert_in_delta props[176], 0.15, 1.0e-6
    assert_in_delta props[178], 5125.0, 1.0e-3
  end

  test "sum adds the items' properties; unknown items give nothing" do
    sum = ItemProperties.sum([@chest, @chest, @sword, 999_999_999])
    assert_in_delta sum[35], 2 * 8.91 + 165.391875, 1.0e-4
    assert ItemProperties.properties(999_999_999) == %{}
  end

  describe "rune set bonuses" do
    # The runes (Item2 ids) of set `set`, by their power.
    defp set_runes(set) do
      for link <- BezgelorData.Store.list(:item_rune_links),
          {:ok, %{itemSetId: ^set} = instance} <- [BezgelorData.Store.get(:item_rune_instances, link.itemRuneInstanceId)],
          do: {link.id, instance.itemSetPower}
    end

    defp wearing(runes), do: [%{item_id: 0, circuit: nil, runes: %{"installed" => runes}, durability: 100}]

    test "set 18's critical severity offset adds to the 1.5 default instead of replacing it" do
      runes = set_runes(18) |> Enum.map(&elem(&1, 0))
      assert runes != [], "ItemSet.json / ItemSetBonus.json not extracted?"
      all = List.flatten(List.duplicate(runes, 4))

      {offsets, _} = BezgelorWorld.ItemProperties.set_bonuses(wearing(all))
      assert offsets[127] > 0

      props = BezgelorWorld.Spell.PlayerProperties.for_character(%{class: 1, level: 50}, wearing(all))
      assert_in_delta props[127], 1.5 + offsets[127], 0.0001
    end

    test "no runes, no bonus" do
      assert {%{} = offsets, %{} = scalars} = BezgelorWorld.ItemProperties.set_bonuses(wearing([]))
      assert offsets == %{} and scalars == %{}
    end
  end
end
