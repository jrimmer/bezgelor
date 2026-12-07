defmodule BezgelorWorld.Cinematic.ArkshipDominionStoryIntro do
  @moduledoc """
  gc102, the Dominion story intro (the empire, Nexus and the journey), played on the first arrival in the
  arkship. Its actors, at the player: the Camera (60100; no cut table: one shot), the asteroids, the arkships,
  transports and attack ships, the Cargo Ship and Nexus (60101-60119). Scene sound VisualEffect 38970
  (Play_GC102_Dominion_Intro_SoundFX, 57.12 s); the Announcer's three lines (39256-39258) with the narration's
  subtitles (LocalizedText 580802-580812).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {39_256, 11_960, [{580_802, 63}, {580_803, 54}]},
    {39_257, 18_030, [{580_805, 13}, {580_806, 74}, {580_808, 52}, {580_809, 61}]},
    {39_258, 13_630, [{580_810, 39}, {580_811, 52}, {580_812, 62}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(38_970, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 57_120,
      actors: [60_100 | Enum.to_list(60_101..60_119)],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionCryo do
  @moduledoc """
  gc075, the Dominion cryo awakening, played when the character wakes after the Cryo Awakening Protocol. Its
  actors, at the player: the Drusera Cryo camera, player and stage (72035-72037; "GC075 - Dominion Waking from
  Cryo"), the logo (72339), the cryo machines (49575) and the two Mechari (49646, 49647). The camera model has
  no cut table: one shot. Scene sound VisualEffect 28865 (Play_gc075_Dominion_Waking_From_Cryo_SoundFX,
  92.71 s); Axis Pheydra (30541, 30543-30546) and the Cryo Operator (30547, 30548, 30453) in turn, with the
  subtitles (LocalizedText 576867, 580231-580248).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {30_541, 18_540, [{576_867, 66}, {580_231, 63}, {580_232, 46}, {580_233, 25}]},
    {30_547, 8180, [{580_234, 11}, {580_235, 65}, {580_236, 38}]},
    {30_543, 16_530, [{580_237, 22}, {580_238, 49}, {580_239, 56}, {580_240, 26}]},
    {30_548, 6180, [{580_241, 18}, {580_242, 71}]},
    {30_544, 5460, [{580_243, 52}]},
    {30_453, 9900, [{580_244, 34}, {580_245, 50}, {580_246, 72}]},
    {30_545, 2510, [{580_247, 23}]},
    {30_546, 4290, [{580_248, 36}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(28_865, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 92_710,
      actors: [72_035, 72_036, 72_037, 72_339, 49_575, 49_646, 49_647],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionTram do
  @moduledoc """
  gc090, the tram to the Medbay (Moving Targets, "Board the tram to the Garden of the Vigilant"), played on
  arriving. Its actors, at the player: the Camera (54979; 45.7 s, one shot), Emperor Myrcalus, the Props, the
  Arkship, the passengers and the Tram (54981-54983, 56300-56336, 57041). Scene sound VisualEffect 34586
  (Play_gc090_Dominion_Tram_To_Medbay_SoundFX, 48.9 s); the Emperor's four lines (30466-30469) with his speech's
  subtitles (LocalizedText 580746-580755).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {30_466, 1900, [{580_746, 25}]},
    {30_467, 10_830, [{580_747, 56}, {580_748, 36}, {580_749, 50}]},
    {30_468, 15_550, [{580_750, 58}, {580_751, 45}, {580_752, 55}, {580_753, 43}]},
    {30_469, 6480, [{580_754, 42}, {580_755, 43}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(34_586, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 45_667,
      actors: [54_979, 54_981, 54_982, 54_983, 56_300, 56_327, 56_329, 56_330, 56_333, 56_334, 56_335, 56_336, 57_041],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionInterrogation do
  @moduledoc """
  dc034, the interrogation of the Particularly Suspicious Citizen (Rise and Shine, objective 19154). Its actors, at
  the player: the Camera, the Player, the Draken and the Spy (62460-62463; the camera model: 9 s, one shot). Scene
  sound VisualEffect 36871 (Play_dc034_..._Cryo_Recovery_..._SFX, 9.13 s).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build_actors(viewer, %{
        duration: 9_130,
        actors: [62_460, 62_461, 62_462, 62_463],
        camera: 0,
        player_on: 1,
        cuts: [0],
        sounds: [{36_871, 0}]
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionSuspiciousCitizen do
  @moduledoc """
  gc253, the Suspicious Citizen (Rise and Shine: the cerebral scan of the Apprehensive Citizens, objective 12875).
  Its actors, at the player: the Camera, the Aurin, the Human, the four Shadowpeeps and the FX (71860-71864,
  71908, 71909, 71922, 72073). Scene sound VisualEffect 48459 (Play_GC253_..._SuspiciousCitizen_FullMix, 20 s);
  the camera model's length is 65.5 s, the mix's 20 s: the scene lasts as its sound.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build_actors(viewer, %{
        duration: 20_000,
        actors: [71_860, 71_861, 71_862, 71_863, 71_864, 71_908, 71_909, 71_922, 72_073],
        camera: 0,
        cuts: [0],
        sounds: [{48_459, 0}]
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionSanctum do
  @moduledoc """
  dc037, the Emperor's Sanctum (Seizing the Saboteur, the "CINEMATIC" objective 19188 after entering the Imperial
  Sanctorium). No scene actor uses its model: the camera follows the Sanctorium's camera spline 17693 (9.9 s).
  Scene sound VisualEffect 36632 (Play_dc037_..._Emperors_Sanctum_..._SFX, 11.05 s).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @doc "Its length (objective 19188 completes when it ends)."
  def duration, do: 11_050

  @impl true
  def build(viewer),
    do: ArkshipScene.build(viewer, %{duration: 11_050, cameras: [{17_693, 0}], sounds: [{36_632, 0}]})
end

defmodule BezgelorWorld.Cinematic.ArkshipDominionDruseraCryo do
  @moduledoc """
  The Cryo Awakening Protocol's opening (the 2015 Reloaded arkship start), Dominion: Drusera saves the character in cryo
  and sends it into the Protocol. Its actors, at the player: "GC069/75 - Drusera Cryo" Camera (72_035; its model:
  59.97 s, one shot), Player (72_036), the Dominion Stage (72_037) and Logo (72_339). No scene sound: Drusera's two
  lines are carried by their subtitles (LocalizedText 618143 Play_Cinematics_DC035_Drusera_01, 5.77 s; 618147
  Drusera_02, 9.43 s, with 618148 and 618149), which the client voices.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [{5_770, [{618_143, 45}]}, {9_430, [{618_147, 29}, {618_148, 53}, {618_149, 45}]}]

  # The scene ends with Drusera's last line (1 s + 5.77 s + 0.5 s + 9.43 s) and a short hold, not with the camera
  # model's 60 s animation (which would hold the player long after the conversation).
  @doc "Its length (the Protocol's guide waits for it)."
  def duration, do: 18_000

  @impl true
  def build(viewer) do
    ArkshipScene.build_actors(viewer, %{
      duration: 18_000,
      actors: [72_035, 72_036, 72_037, 72_339],
      camera: 0,
      player_on: 1,
      cuts: [0],
      sounds: [],
      texts: ArkshipScene.spoken(@lines)
    })
  end
end
