defmodule BezgelorWorld.Cinematic.ShadesEveIntro do
  @moduledoc """
  The Shade's Eve instance arrival (world 3044, ShadesEveInstance): GC122 "Shade's Eve Intro", at the start of the
  Stygian Thicket (WorldZone 4383). Rebuilt from the client's own files, as the Winterfest intro
  (`ProtostarHolidayIntro`, GC126) is laid out:

    * actors: the four GC122 creatures (Creature2 68002 camera, 68003 and 68004 Shadelings, 68005 props), whose
      display infos 36771-36774 are the animated models of
      `Art/Cinematics/Zones/ShadesEve/ShadesEveIntro/Exports/Cine_ShadesEve_ShadesEveIntro__*.m3`;
    * each plays the whole scene with visual effect 19480 (ModelSequence 5664 `Cinematic_Misc_20`, 39 667 ms in all
      four models), as GC126's actors play theirs with 45237 (ModelSequence 7832, its whole-scene animation);
    * the shots: the camera model's `Cinematic_Misc_01`-`05` (9133, 9333, 5200, 4100, 11 767 ms), one shot each,
      cut at the sum of the ones before (GC126: its `Cinematic_Misc_01`-`08` fall within 0.03-0.67 s of the shots
      its capture shows); each on one of the camera model's own cameras, 7-11 (its camera list, header +0x328:
      cameras 6, the default, then 7-11 on bones 5-13; GC126's list is 6 then 7-14, the attach ids its capture shows);
    * the stage: WorldLocation2 46354 (-213.6, -908.5, -292.1), the westmost point of the Stygian Thicket, where
      the zone begins, facing as that location does; no table names it, as with every server-only place. The origin
      is 20 m above that ground: the models are built round an origin over the ground (the props model's lowest
      point is 20 m under it, the Shadelings' 16-25 m: m3 bounding boxes, header +0x390); on the terrain itself the
      scene played under the map (client test, 2026-12-07). No retail capture holds GC122 to give its own origin.
  The sound: the full mix (visual effect 46939, SoundEvent 65985 Play_GC122_ShadesEveIntro_FullMix) with the game
  audio muted (21853), as GC126 plays its own (48773, Play_GC126_Winterfest_Intro_FullMix). The subtitles: the Shade's
  Eve rhyme, texts 681703-681714 (each line, then its echo: "Jack Shade's comin', Sure as death" / "Sure as death" ...
  "But first survive, Until the dawn." / "Until the dawn"); no table gives their times: spread evenly from 2 s to 38 s
  until they are set against the full mix. 39.7 s, cancellable.
  """
  use BezgelorWorld.Cinematic

  # WorldLocation2 46354, 20 m above its terrain (-908.55): the scene's models are built round an origin 20 m over
  # the ground (the props model's lowest point is y -20.0, the Shadelings' -16 to -25)
  @stage {-213.6, -888.5, -292.1}
  # WorldLocation2 46354's facing (quaternion 0, -0.654, 0, 0.757): its yaw
  @angle 2 * :math.atan2(-0.654, 0.757)
  @actors [68_002, 68_003, 68_004, 68_005]
  @actor_visual 19_480
  @camera 68_002
  @mute 21_853
  @full_mix 46_939

  # {text, from, to}: the rhyme's 12 lines, 3 s each from 2 s (no table gives their times)
  @texts for i <- 0..11, do: {681_703 + i, 2000 + i * 3000, 4900 + i * 3000}

  # {delay, attach id}: the camera model's Cinematic_Misc_01-05, each starting where the ones before end
  @shots [{0, 7}, {9133, 8}, {18_466, 9}, {23_666, 10}, {27_766, 11}]

  @doc "The scene's origin and yaw: the GM's live setting (`/c script stage shades_eve`), else the default above."
  @spec stage() :: {{float(), float(), float()}, float()}
  def stage, do: :persistent_term.get({__MODULE__, :stage}, {@stage, @angle})

  @doc "Set the scene's origin and yaw (radians) live, for every viewer until the server restarts."
  @spec put_stage({number(), number(), number()}, number()) :: :ok
  def put_stage(position, yaw), do: :persistent_term.put({__MODULE__, :stage}, {position, yaw})

  @impl true
  def build(viewer) do
    {position, angle} = stage()

    c =
      new(duration: 39_700, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1000))
      |> end_transition(transition(38_700, 0x0, 0))

    c =
      Enum.reduce(@actors, c, fn creature_id, c ->
        add_actor(c, actor(creature_id, 0x6, angle, position), [visual_effect(@actor_visual)])
      end)

    camera = get_actor(c, @camera)

    @texts
    |> Enum.reduce(c, fn {text, from, to}, c -> add_text(c, text, from, to) end)
    |> add_camera(
      Enum.reduce(@shots, [], fn {delay, attach}, cam ->
        cam |> camera_attach(camera, delay, attach) |> camera_transition(delay, 0, 1500, 0, 1500)
      end)
    )
    |> scale_transition(2, 1500, 0, 1500)
    # the sound, on the viewer as GC126's: the game's own audio muted (21853, System_Cinematic_GameAudio_Mute) and the
    # scene's full mix (46939: SoundEvent 65985 Play_GC122_ShadesEveIntro_FullMix, stopped by 65986)
    |> add_keyframes([visual_effect(@mute, viewer.guid), visual_effect(@full_mix, viewer.guid)])
  end
end
