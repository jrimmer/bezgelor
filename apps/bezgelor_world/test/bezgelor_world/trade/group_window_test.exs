defmodule BezgelorWorld.Trade.GroupWindowTest do
  @moduledoc """
  Bind-on-pickup loot looted in a group stays tradable to the listed members,
  from its holder only, until it is closed.
  """
  use ExUnit.Case, async: false

  alias BezgelorData.Store
  alias BezgelorWorld.Trade.{GroupWindow, Rules}

  @item 990_000_001
  @guid 990_000_002

  setup do
    if Process.whereis(GroupWindow) == nil, do: start_supervised!(GroupWindow)
    # A made-up bind-on-pickup item (bind_flags 8), beyond any client id.
    :ets.insert(:bezgelor_data_items, {@item, %{id: @item, bind_flags: 8, max_stack_count: 1}})
    on_exit(fn -> :ets.delete(:bezgelor_data_items, @item) end)
    on_exit(fn -> GroupWindow.close(@guid) end)
    {:ok, _} = Store.get(:items, @item)
    :ok
  end

  defp row(extra \\ %{}), do: Map.merge(%{id: @guid, item_id: @item, character_id: 1, bound: false}, extra)

  test "the holder may trade it to a listed member, nobody else, and not on again" do
    assert Rules.tradable(row(), 2) == {:error, :soulbound}

    GroupWindow.open(@guid, 1, [2, 3])
    assert Rules.tradable(row(), 2) == :ok
    assert Rules.tradable(row(), 4) == {:error, :soulbound}
    assert Rules.tradable(row()) == {:error, :soulbound}
    # Someone else holding it may not pass it on.
    assert Rules.tradable(row(%{character_id: 2}), 3) == {:error, :soulbound}
    # Bound since (equipped): no longer.
    assert Rules.tradable(row(%{bound: true}), 2) == {:error, :soulbound}

    GroupWindow.close(@guid)
    assert Rules.tradable(row(), 2) == {:error, :soulbound}
  end

  test "the holder is told the open windows again at login" do
    GroupWindow.open(@guid, 1, [2])
    assert [%{item_guid: @guid, ms: ms, characters: [{_realm, 2}]}] = GroupWindow.packets(1)
    assert ms > 0 and ms <= GroupWindow.window_ms()
    assert GroupWindow.packets(2) == []
  end
end
