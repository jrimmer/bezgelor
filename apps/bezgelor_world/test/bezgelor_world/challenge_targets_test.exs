defmodule BezgelorWorld.ChallengeTargetsTest do
  @moduledoc """
  General challenges whose target the player cannot produce as written (issue #982): the radishes'
  other pull spells, the sleeping roans of Roan Tipping and the wine glasses of Help Wanted.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Challenge
  alias BezgelorWorld.Zone.PlayerChallenges

  defp running(id) do
    {s, _} = Challenge.unlock(%Challenge{}, id, 0)
    {s, _} = Challenge.activate(s, id, System.system_time(:millisecond), %{force: true})

    %{
      zone_id: 1,
      player_challenges: %{1 => %{challenges: s, character_id: nil, zones: []}},
      player_info: %{},
      entities: %{}
    }
  end

  defp count(state, id), do: PlayerChallenges.get(state, 1).challenges.active[id].count

  defp used(state, creature_id),
    do: PlayerChallenges.activated(state, 1, creature_id, fn st, _ -> st end)

  defp cast(state, spell4_id), do: PlayerChallenges.cast(state, 1, spell4_id, fn st, _ -> st end)

  # 521: the Wiggleroot Radish (33717) offers 37176 (lvl 1), then 38433 (lvl 2) and 38434 (lvl 3) as
  # Gardener's Grip (38432) stacks (prerequisites 12970, 12972).
  test "Everything's Coming Up Radishes counts every pull, not only the first spell" do
    state = running(521) |> cast(37_176) |> cast(38_433) |> cast(38_434)
    assert count(state, 521) == 3
  end

  # 138: "Tip Roan - Activate" (28252) has only an Activate effect and no unit activates with it; the
  # sleeping roans of pane 7578 (19937) activate with the generic 1817.
  test "Roan Tipping counts a sleeping roan used" do
    assert count(used(running(138), 19_937), 138) == 1
  end

  # 708: its target is virtual item 553 "Used wine"; pane 5268 holds the wine glasses and bottles.
  test "Help Wanted counts a wine glass or bottle used" do
    state = running(708) |> used(41_039) |> used(41_043)
    assert count(state, 708) == 2
  end

  test "a General challenge whose target is its pane, or a castable spell, counts as before" do
    # 1039 "Don't Drink the Juice": target and pane 8231 are a TargetGroup.
    assert count(used(running(1039), 53_766), 1039) == 1
    # 521 does not count a use of the radish itself, only the pulls.
    assert count(used(running(521), 33_717), 521) == 0
    # 138 does not count an unrelated cast.
    assert count(cast(running(138), 1817), 138) == 0
  end
end
