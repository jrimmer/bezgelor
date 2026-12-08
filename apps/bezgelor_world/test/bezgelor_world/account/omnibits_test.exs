defmodule BezgelorWorld.Account.OmniBitsTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Account.OmniBits

  test "a drop is 1 OmniBit, 3 for a Signature account (2 as its bonus), one more with the Cosmic drop rate" do
    assert OmniBits.split(0, 0, false, 120) == {1, 0}
    assert OmniBits.split(0, 1, false, 360) == {1, 2}
    assert OmniBits.split(0, 0, true, 120) == {2, 0}
    assert OmniBits.split(0, 1, true, 360) == {2, 2}
  end

  test "the week's limit (120, Signature 360) cuts the base first, then the bonus, and nothing past it" do
    assert OmniBits.weekly_limit(0) == 120 and OmniBits.weekly_limit(1) == 360
    assert OmniBits.split(119, 0, true, 120) == {1, 0}
    assert OmniBits.split(358, 1, false, 360) == {1, 1}
    assert OmniBits.split(360, 1, false, 360) == {0, 0}
  end

  test "the OmniBits burst out of the player, one bit per OmniBit" do
    [notify] = OmniBits.pinata(77, 3)
    assert notify.owner_unit_id == 77 and notify.explosion
    assert length(notify.items) == 3
    assert Enum.all?(notify.items, &(&1.type == :account_currency and &1.item_id == 6 and &1.amount == 1))
    assert OmniBits.pinata(nil, 3) == []
  end
end
