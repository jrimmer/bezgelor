defmodule BezgelorWorld.Quest.ObjectiveChainTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Quest.QuestLog

  # Objective flag 0x1 follows the chain: it waits only while an earlier objective is neither complete
  # nor able to progress. Here objective 1 is sequential (0x2) behind objective 0.
  defp objective(flags), do: %{type: 2, flags: flags, count: 1, data: 0}

  test "a chain-following objective waits behind a blocked step" do
    info = %{objectives: [objective(0), objective(0x2), objective(0x1)]}

    # 0 open: 1 is blocked, so 2 waits.
    refute QuestLog.can_update?(%{objectives: [0, 0, 0]}, info, objective(0x1), 2)
    # 0 done: 1 can progress, so 2 can too.
    assert QuestLog.can_update?(%{objectives: [1, 0, 0]}, info, objective(0x1), 2)
  end
end
