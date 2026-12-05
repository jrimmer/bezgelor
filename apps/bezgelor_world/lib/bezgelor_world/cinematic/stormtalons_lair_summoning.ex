defmodule BezgelorWorld.Cinematic.StormtalonsLairSummoning do
  @moduledoc """
  Stormtalon's summoning in Stormtalon's Lair (world 382): the camera follows Spline2 11335, the world's
  camera spline whose first node is the arena centre where he is summoned (WorldLocation2 12736). Its nodes
  last 17.27 s; 1.5 s transitions in and out (designed, as the other spline cameras).

  The birth itself: VisualEffect 18223 (Play_Stormtalon_Birth_Spell and the birth animations; no spell uses
  it, so the cinematic plays it) at the arena centre.
  """
  use BezgelorWorld.Cinematic

  @spline 11_335
  @duration 17_270

  @impl true
  def build(_viewer) do
    new(id: 0, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(@duration - 1500, 0x0, 0))
    |> scale_transition(2, 1500, 0, 1500)
    |> add_camera(spline_camera(@spline, 0, 0, 1.0) |> camera_transition(0, 0, 1500, 0, 1500))
    |> add_keyframes([visual_effect(18_223, 0, position: {54.27, -11.57, 257.23})])
  end
end
