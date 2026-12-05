defmodule BezgelorWorld.Rewards.RotationClaimsDbTest do
  @moduledoc "A rotation's bonus is paid once, and the claim is in the database (`Rewards.Rotations.claim/4`)."
  use BezgelorDb.DataCase

  alias BezgelorData.Store
  alias BezgelorDb.RewardRotationClaims
  alias BezgelorProtocol.Packets.World.ServerRewardRotationLockedList
  alias BezgelorWorld.Rewards.Rotations

  @now ~U[2026-12-03 15:30:00Z]

  # A public event whose rotation content has an offer at @now.
  defp event_id do
    offered =
      for {type, list} <- Rotations.all(), row <- Rotations.offer(type, list, @now), into: MapSet.new(), do: row.content_id

    Enum.find(1..2_000, fn id ->
      match?({:ok, %{rewardRotationContentId: _}}, Store.get_public_event(id)) and
        MapSet.member?(offered, elem(Store.get_public_event(id), 1).rewardRotationContentId)
    end)
  end

  test "paid once per rotation, listed as done, and offered again after it turns over" do
    {account, character} = account_with_character()
    id = event_id()
    assert id

    assert {:ok, [_ | _]} = Rotations.claim(character.id, account.id, id, @now)
    assert Rotations.claim(character.id, account.id, id, @now) == :none

    assert [claim] = RewardRotationClaims.current(character.id, @now)
    assert claim.rewards != []

    assert %ServerRewardRotationLockedList{rewards: [_ | _] = locked} =
             List.last(Rotations.packets_at(@now, character.id))

    assert Enum.all?(locked, &(is_integer(&1.content_id) and is_integer(&1.flags)))

    later = DateTime.add(@now, 2 * 86_400, :second)
    assert %ServerRewardRotationLockedList{rewards: []} = List.last(Rotations.packets_at(later, character.id))
  end

  test "without the client tables nothing is offered" do
    assert Rotations.usable(%{1 => []}, %{}, %{1 => %{}}) == %{}
    assert Rotations.usable(%{1 => []}, %{1 => %{}}, %{}) == %{}
    assert Rotations.usable(%{1 => []}, %{1 => %{}}, %{1 => %{}}) == %{1 => []}
  end
end
