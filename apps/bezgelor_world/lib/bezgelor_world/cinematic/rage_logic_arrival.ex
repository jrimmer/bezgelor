defmodule BezgelorWorld.Cinematic.RageLogicArrival do
  @moduledoc """
  "GC183 - Rage Logic Arrival": the group's ships come down to Asteroid DU-23, in the manner of an old black-and-white film with
  the mission's title. Played to each player who lands there (world 1627, `BezgelorWorld.Scripts.RageLogicSpeeders`).

  No capture holds it: it is a reconstruction from the client's data and a retail recording
  (https://www.youtube.com/watch?v=FuS35KQq2RQ&t=157s to 3:06).

  From the client data:

    * the three actors, Creature2 70039 (camera), 70040 (title and film grain) and 70041 (ships). The sequence
      "Cinematic_Misc_00" (7832, played by VisualEffect 45237) of their models runs through the whole cinematic, 33 ms to 27.7 s;
    * the camera's attachments 7, 8 and 9 are its three shots; "Cinematic_Misc_01" to "_03" cut them at 7.5 s and 12.367 s;
    * where it stands: the map has the ships' model as prop 6879153, landed, at `@origin` without a rotation, which for a unit is
      a half turn. The ship actor is bound to that prop, so it is not there twice;
    * the sound, VisualEffect 48271 (Play_GC183_RageLogic_Arrival_FullMix), with 21853 muting the game's audio.

  From the recording: black at the start and over the last second, no subtitles, and black and white until the camera passes
  behind a rock 19 s in. Guessed: that the black and white is VisualEffect 46873, the sky "CinematicVintageOuterspace" (its colour
  saturation is 0 and it shows stars alone, as the recording does).
  """
  use BezgelorWorld.Cinematic

  @camera 70_039
  @title 70_040
  @ships 70_041
  @ships_prop 6_879_153
  @origin {-287.99722, -709.83466, -32.005035}

  @whole_sequence 45_237
  @mute_game_audio 21_853
  @sound 48_271
  @black_and_white 46_873
  @colour_at 19_000

  # {attachment of the camera, when its shot begins}
  @shots [{7, 0}, {8, 7_467}, {9, 12_333}]
  @duration 27_667

  # (No cinematic id: the client's Cinematic table ends at 104.)
  @impl true
  def build(viewer) do
    c =
      new(duration: @duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1000))
      |> end_transition(transition(@duration - 1000, 0x0, 0, 1000, 0, 1000))

    c =
      for {creature, opts} <- [{@camera, []}, {@title, []}, {@ships, [prop: @ships_prop]}], reduce: c do
        c -> add_actor(c, actor(creature, 0x6, :math.pi(), @origin, opts), [visual_effect(@whole_sequence)])
      end

    camera = get_actor(c, @camera)

    shots =
      for {attachment, delay} <- @shots, reduce: [] do
        shots -> shots |> camera_attach(camera, delay, attachment) |> camera_transition(delay, 0)
      end

    c
    |> add_camera(shots)
    |> scale_transition(2, 1500, 0, 1500)
    |> add_keyframes([
      visual_effect(@black_and_white, viewer.guid, duration: @colour_at),
      visual_effect(@mute_game_audio, viewer.guid),
      visual_effect(@sound, viewer.guid)
    ])
  end

  @doc "How long it runs (ms)."
  def duration_ms, do: @duration
end
