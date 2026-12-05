defmodule BezgelorWorld.Cinematic.ArkshipExileCryo do
  @moduledoc """
  gc069, the Exile arkship's cryo awakening (the Gambler's Ruin, world 1537): played when the character wakes
  in its cryopod after the Cryo Awakening Protocol. Its actors, at the player: the Cryo System (48117,
  Cine_ExileArcShip_WakingFromCryo) and the Dead Body (50689), whose model carries the camera: its cut table
  (89 s, 10 cuts) gives the attachments 7-16 and their starts. Scene sound VisualEffect 27675
  (Play_gc069_Exilecryo_SoundFX, 91.38 s); the Cryo Operator's five lines (30521-30524, 30526) then Deadeye
  Brightland's five (30638, 30637, 30639-30641). See `ArkshipScene.build_actors/2`.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [
    {30_521, 6_840},
    {30_522, 1_540},
    {30_523, 11_730},
    {30_524, 10_110},
    {30_526, 2_900},
    {30_638, 6_890},
    {30_637, 4_980},
    {30_639, 5_410},
    {30_640, 5_290},
    {30_641, 4_740}
  ]

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build_actors(viewer, %{
        duration: 89_000,
        actors: [48_117, 50_689],
        camera: 1,
        cuts: [0, 8_267, 15_500, 26_667, 33_067, 39_133, 47_100, 64_800, 70_700, 75_300],
        sounds: ArkshipScene.sequence(27_675, @lines)
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileSadie do
  @moduledoc """
  dc035, Sadie wakes from cryo (Cryo Crisis, the Cryo Controls used): VisualEffect 28866
  (Play_dc035_SadieCryoWakeup_SoundFX, 18.5 s), Deadeye's line 30643 (6.06 s). Its actors, at the player: the
  Camera (52457), Deadeye (52452), Sadie (52453) and the Props (52456); the camera model has no cut table: one
  shot on its first attachment.
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build_actors(viewer, %{
        duration: 18_500,
        actors: [52_457, 52_452, 52_453, 52_456],
        camera: 0,
        cuts: [0],
        sounds: ArkshipScene.sequence(28_866, [{30_643, 6_060}])
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileBridge do
  @moduledoc """
  dc038, the Command Deck (bridge) introduction, played on arriving there: VisualEffect 29032
  (Play_dc038_BridgeIntro_SoundFX, 24.04 s), the Captain's two lines (30766, 30767) and the Computer's (30768);
  cameras: the bridge's splines 16756 (15 s), 16746 (5 s), 16760 (9.9 s).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build(viewer, %{
        duration: 24_040,
        cameras: [{16_756, 0}, {16_746, 15_000}, {16_760, 20_000}],
        sounds: ArkshipScene.sequence(29_032, [{30_766, 8_300}, {30_767, 3_670}, {30_768, 7_960}])
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileTram do
  @moduledoc """
  gc061, the tram to the Medbay (Cryo Crisis "Ride the tram to the Medbay"), played on arriving there. Its
  actors, at the player: the Camera (50703; its model: 43.3 s, one shot), the Ships, the Proxy Planet, Deadeye and
  Sadie Brightland, the posters, the workers, Dagun, the Props and an Exile Guard (50701-50712, 52260). Scene sound
  VisualEffect 28221 (Play_gc061_TramToMedbay_SoundFX, 44.8 s); Deadeye's four lines (30644-30647).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @lines [{30_644, 2_820}, {30_645, 10_370}, {30_646, 15_690}, {30_647, 6_530}]

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build_actors(viewer, %{
        duration: 43_333,
        actors: [50_703, 50_701, 50_702, 50_704, 50_705, 50_706, 50_707, 50_708, 50_709, 50_710, 50_711, 50_712, 52_260],
        camera: 0,
        cuts: [0],
        sounds: ArkshipScene.sequence(28_221, @lines)
      })
end
