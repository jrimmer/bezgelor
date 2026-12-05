defmodule BezgelorWorld.Cinematic.StormtalonsLairIntro do
  @moduledoc """
  The arrival in Stormtalon's Lair (world 382): the camera follows Spline2 14199, the world's other camera spline, which starts at the centre of the zealots' ring (the intro rush, objective 539)
  and pulls back towards the High Priest. Its nodes last 4.97 s; 1.5 s transitions (designed).
  """
  use BezgelorWorld.Cinematic

  @spline 14_199
  @duration 4_970

  @impl true
  def build(_viewer) do
    new(id: 0, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(@duration - 1500, 0x0, 0))
    |> scale_transition(2, 1500, 0, 1500)
    |> add_camera(spline_camera(@spline, 0, 0, 1.0) |> camera_transition(0, 0, 1500, 0, 1500))
  end
end
