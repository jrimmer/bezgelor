defmodule BezgelorWorld.Spell.UnrunEventUnitsTest do
  @moduledoc """
  The units of an Explorer event the server does not run are not spawned (Zone.SceneProps).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Zone.SceneProps

  test "the Explorer event avalanches are not spawned; a yeti is" do
      assert SceneProps.unrun_event?(15_615)
      assert SceneProps.unrun_event?(26_621)
      refute SceneProps.unrun_event?(51_126)
  end
end
