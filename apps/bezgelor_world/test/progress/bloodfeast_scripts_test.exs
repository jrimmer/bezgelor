defmodule BezgelorWorld.Progress.BloodfeastScriptsTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Progress.Engine

  # A Bloodfeast Head Pike counts for "Headhunter" (script 4198), the Bloodfeast Altar for "Bloodfire Revelry" (4208).
  test "pike and altar uses count for their scripts" do
    assert {:script, 4198, 0, 1} in Engine.probes({:activate, 9993, 0, 0})
    assert {:script, 4208, 0, 1} in Engine.probes({:activate, 10_446, 0, 0})
    assert Engine.probes({:activate, 1, 0, 0}) == [{:interact, 1, 0, 1}]
  end
end
