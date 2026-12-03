defmodule BezgelorWorld.Rewards.RotationsTest do
  use ExUnit.Case, async: true

  alias BezgelorProtocol.Packets.World.{ServerRewardRotationLockedList, ServerRewardRotations}
  alias BezgelorWorld.Rewards.Rotations

  @dungeons 1

  test "one ServerRewardRotations per content type, then the locked list" do
    packets = Rotations.packets_at(~U[2026-12-03 15:30:00Z])
    assert length(packets) == map_size(Rotations.all()) + 1
    assert %ServerRewardRotationLockedList{rewards: []} = List.last(packets)
    assert Enum.all?(Enum.drop(packets, -1), &match?(%ServerRewardRotations{rotations: [_ | _]}, &1))
  end

  test "dungeons: each of the seven gets an essence and a bonus, one an item, for 2 hours" do
    list = Rotations.all()[@dungeons]
    rows = Rotations.offer(@dungeons, list, ~U[2026-12-03 15:30:00Z])

    by_content = Enum.group_by(rows, & &1.content_id, & &1.reward_type)
    assert map_size(by_content) == 7
    assert Enum.all?(by_content, fn {_, types} -> 2 in types and 3 in types end)
    assert Enum.count(rows, &(&1.reward_type == 1)) == 1

    # 16:00 is the end of the 14:00-16:00 rotation: 30 minutes left.
    assert_in_delta hd(rows).expires_in_days, 30 / 1440, 1.0e-6
    assert rows |> Enum.map(& &1.rotation_id) |> Enum.uniq() |> length() == length(rows)
  end

  test "the next rotation is the next one retail offered, and the list wraps around" do
    list = Rotations.all()[@dungeons]
    a = Rotations.offer(@dungeons, list, ~U[2026-12-03 15:30:00Z])
    b = Rotations.offer(@dungeons, list, ~U[2026-12-03 17:30:00Z])
    c = Rotations.offer(@dungeons, list, DateTime.add(~U[2026-12-03 15:30:00Z], length(list) * 7200))

    rewards = &Enum.map(&1, fn r -> {r.content_id, r.reward_type, r.reward_id} end)
    assert rewards.(a) == rewards.(c)
    assert a != b
  end
end
