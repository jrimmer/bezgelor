defmodule BezgelorWorld.Cinematic.NorthernWildsEmpoweredTower do
  @moduledoc """
  The Ancient Tower of Northern Wilds coming back to power, played when "Empowered Tower" (quest 3486) is
  completed: 17 s, a spline camera (Spline2 3881) with 1.5 s transitions, and two visual effects on the
  player (21853, 7668). No actor and no subtitle. Values are those of a recorded play (world 426).
  """
  use BezgelorWorld.Cinematic

  @impl true
  def build(viewer) do
    new(id: 0, duration: 17_000, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(15_500, 0x0, 0))
    |> scale_transition(2, 1500, 0, 1500)
    |> add_camera(spline_camera(3881, 0, 0, 1.0) |> camera_transition(0, 0, 1500, 0, 1500))
    |> add_keyframes([visual_effect(21_853, viewer.guid), visual_effect(7668, viewer.guid)])
  end
end
