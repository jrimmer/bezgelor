defmodule BezgelorWorld.CreatureUnitFlagsTest do
  @moduledoc "ServerUnitFlags after a creature's create (`BezgelorData.UnitFlags`)."
  use ExUnit.Case, async: true

  import Bitwise

  alias BezgelorData.{Store, UnitFlags}
  alias BezgelorProtocol.Packets.World.ServerUnitFlags
  alias BezgelorProtocol.PacketWriter

  test "the words are the client's columns with the listed bits added and removed" do
    {id, [add, remove, ui_add, ui_remove]} = Enum.at(UnitFlags.all(), 0)
    {:ok, row} = Store.get_creature_full(id)
    {flags, ui_flags} = UnitFlags.get(id)

    assert (flags &&& add) == add and (flags &&& remove) == 0
    assert flags == ((row.flags ||| add) &&& bnot(remove) &&& 0xFFFFFFFF)
    assert ui_flags == ((row.uiFlags ||| ui_add) &&& bnot(ui_remove) &&& 0xFFFFFFFF)
  end

  test "no entry changes the corpse bit of the second word" do
    for {_id, [_, _, ui_add, ui_remove]} <- UnitFlags.all() do
      assert ((ui_add ||| ui_remove) &&& 0x100) == 0
    end
  end

  test "the Rowsdowers of Rowsdower at Stake (32882, 33385) are sent without uiFlags 0x1, which hides a unit's health" do
    # With it the client has no health for the unit: no target frame, and the placeholder "44" in the holdout window
    # for each Rowsdower a run defends. The file's other bit for them, 0x20, stays.
    for id <- [32_882, 33_385] do
      {:ok, row} = Store.get_creature_full(id)
      {flags, ui_flags} = UnitFlags.get(id)

      assert (row.uiFlags &&& 0x1) == 0, "the row of #{id} does not hide its health"
      assert flags == row.flags
      assert ui_flags == (row.uiFlags ||| 0x20)
    end
  end

  test "an unlisted creature has none" do
    assert UnitFlags.get(1) == nil
    assert UnitFlags.get(nil) == nil
  end

  test "the packet is the unit id and the two words" do
    packet = %ServerUnitFlags{unit_id: 7, flags: 0x40000000, ui_flags: 2}
    {:ok, writer} = ServerUnitFlags.write(packet, PacketWriter.new())
    assert PacketWriter.to_binary(writer) == <<7::little-32, 0x40000000::little-32, 2::little-32>>
  end
end
