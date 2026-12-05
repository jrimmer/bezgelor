defmodule BezgelorWorld.Cinematic.StormtalonsLairIntro do
  @moduledoc """
  The arrival in Stormtalon's Lair (world 382): the camera follows Spline2 14199, the world's other camera spline, which starts at the centre of the zealots' ring (the intro rush, objective 539)
  and pulls back towards the High Priest. Its nodes last 4.97 s; 1.5 s transitions (designed).

  On the player: the intro music (VisualEffect 24045, Play_Stormtalon_Dungeon_Intro) and the cinematic's
  sound (46480, Play_dc032_Stormtalon_Dungeon_Intro_SFX); the faction contact's voiced line as subtitle
  (LocalizedText 431375 Belle Walker for the Exiles, 431393 Axis Pheydra for the Dominion, both
  `*_StormtalonIntro`).
  """
  use BezgelorWorld.Cinematic

  @spline 14_199
  @duration 4_970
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
