defmodule BezgelorWorld.Zone.PlayerChallengesActivationTest do
  @moduledoc """
  Using a challenge object credits the player who used it, and only that player, as before
  Item and Collect challenges counted uses (bez-8brj, Pilfering Pearls).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Challenge
  alias BezgelorWorld.Zone.PlayerChallenges

  @pearls 328
  @mollusk 26_462

  defp active_pearls do
    {s, _} = Challenge.unlock(%Challenge{}, @pearls, 0)
    {s, _} = Challenge.activate(s, @pearls, System.system_time(:millisecond), %{force: true})
    s
  end

  test "the user of the mollusk gets the count; another player on the same challenge does not" do
    player = fn -> %{challenges: active_pearls(), character_id: nil, zones: [1305]} end

    state = %{
      zone_id: 1387,
      player_challenges: %{1 => player.(), 2 => player.()},
      player_info: %{},
      entities: %{}
    }

    state = PlayerChallenges.activated(state, 1, @mollusk, fn state, _ -> state end)

    assert PlayerChallenges.get(state, 1).challenges.active[@pearls].count == 1
    assert PlayerChallenges.get(state, 2).challenges.active[@pearls].count == 0
  end
end
