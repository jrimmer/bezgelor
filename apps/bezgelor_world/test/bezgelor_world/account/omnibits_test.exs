defmodule BezgelorWorld.Account.OmniBitsTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Account.OmniBits

  test "a gain credits the base, and a Signature account twice that again as its bonus" do
    assert OmniBits.split(15, 0, 0, 100_000) == {15, 0}
    assert OmniBits.split(15, 0, 1, 200_000) == {15, 30}
  end

  test "the week's limit cuts the base first, then the bonus, and nothing past it" do
    assert OmniBits.split(15, 99_990, 0, 100_000) == {10, 0}
    assert OmniBits.split(15, 199_970, 1, 200_000) == {15, 15}
    assert OmniBits.split(15, 200_000, 1, 200_000) == {0, 0}
  end

  test "the OmniBits burst out of the player, one bit per OmniBit" do
    [notify] = OmniBits.pinata(77, 45)
    assert notify.owner_unit_id == 77 and notify.explosion
    assert length(notify.items) == 45
    assert Enum.all?(notify.items, &(&1.type == :account_currency and &1.item_id == 6 and &1.amount == 1))
    assert OmniBits.pinata(nil, 45) == []
  end
end
