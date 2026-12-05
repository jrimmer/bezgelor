defmodule BezgelorWorld.Cinematic.CrimsonIsleOnCreate do
  @moduledoc """
  The Crimson Isle arrival, played by the Crimson Isle map script to a player without "Mind the Mines, Scrap the
  Scrab" (5593): the recorded retail scene gc011 (Chua Arrival: the drill, Lieutenant Ticus, Mondo Zax; 20.4 s),
  played around the player (`BezgelorWorld.Cinematic.Recorded`). The earlier hand-built version asked for a
  camera spline 72364 that does not exist (72364 is one of the scene's actors).
  """
  use BezgelorWorld.Cinematic

  @impl true
  def build(_viewer), do: BezgelorWorld.Cinematic.Recorded.cinematic("gc011_w870_20400")
end
