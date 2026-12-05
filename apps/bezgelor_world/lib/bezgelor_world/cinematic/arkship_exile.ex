defmodule BezgelorWorld.Cinematic.ArkshipExileCryo do
  @moduledoc """
  gc069, the Exile arkship's cryo awakening (the Gambler's Ruin, world 1537): played when the character wakes
  in its cryopod after the Cryo Awakening Protocol. Its actors, at the player: the Cryo System (48117,
  Cine_ExileArcShip_WakingFromCryo) and the Dead Body (50689), whose model carries the camera: its cut table
  (89 s, 10 cuts) gives the attachments 7-16 and their starts. Scene sound VisualEffect 27675
  (Play_gc069_Exilecryo_SoundFX, 91.38 s); the Cryo Operator (30521-30524, 30526) and Deadeye Brightland
  (30638, 30637, 30639-30641) in turn, with the scene's subtitles (LocalizedText 578524-578547), each group on
  its line. See `ArkshipScene.build_actors/2`.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  # Spoken in turn (the subtitles' order: the operator, then Deadeye, ...), each line with its subtitles.
  @lines [
    {30_521, 6_840, [{578_524, 15}, {578_525, 73}, {578_526, 51}]},
    {30_638, 6_890, [{578_527, 47}, {578_528, 24}]},
    {30_522, 1_540, [{578_529, 33}]},
    {30_637, 4_980, [{578_530, 23}, {578_531, 44}]},
    {30_523, 11_730, [{578_532, 25}, {578_533, 37}, {578_534, 27}, {578_535, 51}, {578_536, 25}]},
    {30_639, 5_410, [{578_537, 27}, {578_538, 25}, {578_539, 18}]},
    {30_524, 10_110, [{578_540, 39}, {578_541, 29}, {578_542, 42}]},
    {30_640, 5_290, [{578_543, 5}, {578_544, 62}]},
    {30_526, 2_900, [{578_545, 51}]},
    {30_641, 4_740, [{578_546, 5}, {578_547, 50}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(27_675, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 89_000,
      actors: [48_117, 50_689],
      camera: 1,
      cuts: [0, 8_267, 15_500, 26_667, 33_067, 39_133, 47_100, 64_800, 70_700, 75_300],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipExileSadie do
  @moduledoc """
  dc035, Sadie wakes from cryo (Cryo Crisis, the Cryo Controls used): VisualEffect 28866
  (Play_dc035_SadieCryoWakeup_SoundFX, 18.5 s), Deadeye's line 30643 (6.06 s) with its subtitles (585030-585032). Its actors, at the player: the
  Camera (52457), Deadeye (52452), Sadie (52453) and the Props (52456); the camera model has no cut table: one
  shot on its first attachment.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(28_866, [{30_643, 6_060, [{585_030, 14}, {585_031, 23}, {585_032, 27}]}])

    ArkshipScene.build_actors(viewer, %{
      duration: 18_500,
      actors: [52_457, 52_452, 52_453, 52_456],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipExileBridge do
  @moduledoc """
  dc038, the Command Deck (bridge) introduction, played on arriving there: VisualEffect 29032
  (Play_dc038_BridgeIntro_SoundFX, 24.04 s), the Captain's two lines (30766, 30767) and the Computer's (30768)
  (no subtitle rows exist for them). No scene actor carries a camera here (its scene model is used by no table
  row; its only actors are a siren and a Dominion ship), so the camera follows the Command Deck's camera
  splines, as the recorded spline cinematics do (7 of 9): in id order, each from the previous one's end:
  16746 (4.97 s) at 0, 16756 (14.97 s) at 5 s, 16760 (9.93 s) at 20 s.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build(viewer, %{
        duration: 30_000,
        cameras: [{16_746, 0}, {16_756, 5_000}, {16_760, 20_000}],
        sounds: ArkshipScene.sequence(29_032, [{30_766, 8_300}, {30_767, 3_670}, {30_768, 7_960}])
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileTram do
  @moduledoc """
  gc061, the tram to the Medbay (Cryo Crisis "Ride the tram to the Medbay"), played on arriving there. Its
  actors, at the player: the Camera (50703; its model: 43.3 s, one shot), the Ships, the Proxy Planet, Deadeye and
  Sadie Brightland, the posters, the workers, Dagun, the Props and an Exile Guard (50701-50712, 52260). Scene sound
  VisualEffect 28221 (Play_gc061_TramToMedbay_SoundFX, 44.8 s); Deadeye's four lines (30644-30647) with their
  subtitles (578497-578506).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {30_644, 2_820, [{578_497, 36}]},
    {30_645, 10_370, [{578_498, 55}, {578_499, 64}, {578_500, 36}, {578_501, 59}]},
    {30_646, 15_690, [{578_502, 42}, {578_503, 63}, {578_504, 55}]},
    {30_647, 6_530, [{578_505, 57}, {578_506, 22}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(28_221, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 43_333,
      actors: [50_703, 50_701, 50_702, 50_704, 50_705, 50_706, 50_707, 50_708, 50_709, 50_710, 50_711, 50_712, 52_260],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipExileStoryIntro do
  @moduledoc """
  gc101, the Exile story intro (the Exiles' flight and the discovery of Nexus), played on the first arrival in the
  arkship. Its actors, at the player: the Camera (60039; its model has no cut table: one shot), the Cargo Ship, the
  Dominion and Exile attack ships, the Exile transports and arkships, Nexus, the Wreckage and the FX (60040-60053,
  63250). Scene sound VisualEffect 38966 (Play_GC101_Exile_Intro_SoundFX, 52.79 s); the Announcer's three lines
  (39224, 39253, 39254) with the narration's subtitles (LocalizedText 580792-580800, three to a line).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {39_224, 11_510, [{580_792, 53}, {580_793, 51}, {580_794, 49}]},
    {39_253, 11_580, [{580_795, 26}, {580_796, 33}, {580_797, 75}]},
    {39_254, 14_640, [{580_798, 28}, {580_799, 75}, {580_800, 48}]}
  ]

  @impl true
  def build(viewer) do
    {sounds, texts} = ArkshipScene.voiced(38_966, @lines)

    ArkshipScene.build_actors(viewer, %{
      duration: 52_790,
      actors: [60_039 | Enum.to_list(60_040..60_053)] ++ [63_250],
      camera: 0,
      cuts: [0],
      sounds: sounds,
      texts: texts
    })
  end
end

defmodule BezgelorWorld.Cinematic.ArkshipExileDruseraCryo do
  @moduledoc """
  The Cryo Awakening Protocol's opening (the 2015 Reloaded arkship start), Exile: Drusera saves the character in cryo
  and sends it into the Protocol. Its actors, at the player: "GC069/75 - Drusera Cryo" Camera (71_983; its model:
  59.97 s, one shot), Player (72_019), the Exile Stage (71_984) and Logo (72_278). No scene sound: Drusera's two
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
      actors: [71_983, 72_019, 71_984, 72_278],
      camera: 0,
      player_on: 1,
      cuts: [0],
      sounds: [],
      texts: ArkshipScene.spoken(@lines)
    })
  end
end
