defmodule BezgelorWorld.RuneItemMessageTest do
  @moduledoc """
  The item message of a rune-carrying item must be the same whether the item is
  just created (ServerItemAdd after a grant) or loaded from the database (the
  login inventory): production report 5 crashed the client on an item added
  with /c item add and not on the same item after a relog (bez-x8q7).
  """
  use BezgelorDb.DataCase

  alias BezgelorProtocol.Packets.World.{NetworkItem, ServerItemAdd}
  alias BezgelorWorld.Inventory

  @rundown 84_804
  @gear 1219

  setup do
    {_account, character} = account_with_character()
    %{cid: character.id}
  end

  defp give(cid, item_id) do
    {:ok, model} = cid |> Inventory.load() |> Inventory.create(item_id, 1, :player_requested)
    {:ok, packets} = Inventory.commit(model, reason: :gm)
    [%ServerItemAdd{} = add] = Enum.filter(packets, &match?(%ServerItemAdd{}, &1))
    add
  end

  defp loaded(cid, item_id),
    do: cid |> BezgelorDb.Inventory.get_items() |> Enum.find(&(&1.item_id == item_id))

  @fields [
    :guid,
    :item_id,
    :random_glyph_data,
    :random_circuit_data,
    :glyphs,
    :charges,
    :durability,
    :stack_count,
    :location,
    :bag_index
  ]

  test "a granted rune item and the same item loaded from the database carry the same item fields",
       %{cid: cid} do
    for id <- [@rundown, @gear] do
      add = give(cid, id)
      login = cid |> loaded_row(id) |> NetworkItem.from_db()

      assert Map.take(Map.from_struct(add), @fields) == Map.take(login, @fields),
             "item #{id}: the add path and the login path differ"

      # The rune fields are not empty: the item has slot types and one glyph entry per slot.
      assert add.random_glyph_data != 0 and add.glyphs != []
      assert Bitwise.bsr(add.random_circuit_data, 56) >= 1
    end
  end

  test "the bytes of the item are the same on both paths (only the 6-bit reason may differ)", %{
    cid: cid
  } do
    alias BezgelorProtocol.PacketWriter

    for id <- [@rundown, @gear] do
      add = give(cid, id)
      login = cid |> loaded_row(id) |> NetworkItem.from_db()

      item_bytes = fn m ->
        PacketWriter.new() |> NetworkItem.write_item(m) |> PacketWriter.to_binary()
      end

      assert item_bytes.(Map.from_struct(add)) == item_bytes.(login)
    end
  end

  defp loaded_row(cid, item_id), do: loaded(cid, item_id)
end
