defmodule BezgelorWorld.CreatureVisualEffectsTest do
  @moduledoc "ServerSpellVisualListAdd after a creature's create (`BezgelorData.CreatureVisualEffects`)."
  use ExUnit.Case, async: true

  alias BezgelorData.CreatureVisualEffects
  alias BezgelorProtocol.Packets.World.ServerSpellVisualListAdd
  alias BezgelorProtocol.PacketWriter

  test "the listed effects, without the timed ones" do
    assert CreatureVisualEffects.get(9598) == [6523]
    assert CreatureVisualEffects.get(1) == []
    assert CreatureVisualEffects.all() |> Map.values() |> Enum.all?(&(&1 != []))
  end

  test "the packet is a count and one bit-packed record per effect" do
    write = fn effects ->
      {:ok, writer} = ServerSpellVisualListAdd.write(%ServerSpellVisualListAdd{effects: effects}, PacketWriter.new())
      PacketWriter.to_binary(writer)
    end

    assert write.([]) == <<0::little-32>>
    effect = %{effect_id: 1, unit_id: 2, visual_effect_id: 6523}
    # 32 bits of count; then 32 + 32 + 3 * 17 + 32 + 3 * 32 = 243 bits for one record.
    assert byte_size(write.([effect])) == 4 + 31
  end
end
