defmodule BezgelorWorld.Cinematic.RecordedTest do
  use ExUnit.Case, async: true

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.Recorded

  # The Northern Wilds tower cinematic (world 426, 17 s): 12 messages, two visual effects on the player.
  test "a recorded cinematic plays its messages with the viewer as the player" do
    c = Recorded.cinematic("cin0_w426_17000")
    assert c.duration == 17_000

    packets = Cinematic.packets(c, %{guid: 4242})
    assert length(packets) == 12

    effects = for %World.ServerCinematicVisualEffectAdd{} = e <- packets, do: e
    assert Enum.map(effects, & &1.visual_effect_id) == [21_853, 7668]
    assert Enum.all?(effects, &(&1.unit_id == 4242))
  end

  test "an unknown name has no cinematic" do
    assert Recorded.cinematic("no_such_cinematic") == nil
  end
end
