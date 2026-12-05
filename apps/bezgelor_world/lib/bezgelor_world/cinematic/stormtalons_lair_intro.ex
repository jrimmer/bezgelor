defmodule BezgelorWorld.Cinematic.StormtalonsLairIntro do
  @moduledoc """
  The arrival in Stormtalon's Lair (world 382), cinematic dc032: the camera follows Spline2 14199, the world's
  other camera spline, which starts at the centre of the zealots' ring (the intro rush, objective 539; update
  notes: the Kill Pell challenge "starts after the cinematic triggers") and pulls back towards the High Priest
  (4.97 s of nodes; 1.5 s transitions, designed).

  Its length is that of its sound: Play_dc032_Stormtalon_Dungeon_Intro_SFX (VisualEffect 46480) is 16.21 s and
  also holds the faction contact's line (Belle Walker 12.68 s, Axis Pheydra 19.26 s), so the voice comes from
  it; the intro music is VisualEffect 24045 (Play_Stormtalon_Dungeon_Intro, 18.03 s). The line is shown as
  subtitle: LocalizedText 431375 (Exiles) or 431393 (Dominion).
  """
  use BezgelorWorld.Cinematic

  @spline 14_199
  @duration 16_210
  @dominion 166
  @line %{@dominion => 431_393}
  @exile_line 431_375

  @impl true
  def build(viewer) do
    new(id: 0, duration: @duration, flags: 0x7, cancel: 2)
    |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
    |> end_transition(transition(@duration - 1500, 0x0, 0))
    |> scale_transition(2, 1500, 0, 1500)
    |> add_camera(spline_camera(@spline, 0, 0, 1.0) |> camera_transition(0, 0, 1500, 0, 1500))
    |> add_keyframes([visual_effect(24_045, viewer.guid), visual_effect(46_480, viewer.guid)])
    |> add_text(Map.get(@line, viewer[:faction], @exile_line), 0, @duration)
  end
end
