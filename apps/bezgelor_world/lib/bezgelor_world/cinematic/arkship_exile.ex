defmodule BezgelorWorld.Cinematic.ArkshipExileCryo do
  @moduledoc """
  gc069, the Exile arkship's cryo awakening (the Gambler's Ruin, world 1537): played when the character wakes
  in its cryopod after the Cryo Awakening Protocol. Scene sound VisualEffect 27675 (Play_gc069_Exilecryo_SoundFX,
  91.38 s); the Cryo Operator's five lines (30521-30524, 30526) then Deadeye Brightland's five (30638, 30637,
  30639-30641); cameras: the cryopods' splines 16701 and 16429 (9.9 s each). See `ArkshipScene`.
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
      ArkshipScene.build(viewer, %{
        duration: 91_380,
        cameras: [{16_701, 0}, {16_429, 9_900}],
        sounds: ArkshipScene.sequence(27_675, @lines)
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileSadie do
  @moduledoc """
  dc035, Sadie wakes from cryo (Cryo Crisis, the Cryo Controls used): VisualEffect 28866
  (Play_dc035_SadieCryoWakeup_SoundFX, 18.5 s), Deadeye's line 30643 (6.06 s); camera: spline 16428, which
  starts at the Cryo Controls (10 s).
  """
  use BezgelorWorld.Cinematic
  alias BezgelorWorld.Cinematic.ArkshipScene

  @impl true
  def build(viewer),
    do:
      ArkshipScene.build(viewer, %{
        duration: 18_500,
        cameras: [{16_428, 0}],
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

defmodule BezgelorWorld.Cinematic.ArkshipExileDeparture do
  @moduledoc """
  gc071, leaving the arkship for Nexus (a Departures Terminal): VisualEffect 27971
  (Play_gc071_ExileArkExit_SoundFX, 22.59 s) and the chosen zone's dispatcher: Northern Wilds 30537 / 30540
  (11.53 s each), Everstar Grove 30534 / 30536 (14.01 s, 9.6 s). Camera: spline 20054 from the docking bay
  (14.7 s; 20218-20221 start at the same point). Its length covers the longer of the sound and the lines; the
  player is moved to Nexus when it ends.
  """
  alias BezgelorWorld.Cinematic.ArkshipScene

  @duration 25_200
  @dispatcher %{
    "northern_wilds" => [{30_537, 11_530}, {30_540, 11_530}],
    "everstar_grove" => [{30_534, 14_010}, {30_536, 9_600}]
  }

  @doc "Its length (the teleport waits for it)."
  def duration, do: @duration

  @doc "The departure cinematic module for a destination key."
  def for_destination("everstar_grove"), do: BezgelorWorld.Cinematic.ArkshipExileDepartureEG
  def for_destination(_), do: BezgelorWorld.Cinematic.ArkshipExileDepartureNW

  @doc false
  def build(viewer, destination),
    do:
      ArkshipScene.build(viewer, %{
        duration: @duration,
        cameras: [{20_054, 0}],
        sounds: ArkshipScene.sequence(27_971, @dispatcher[destination])
      })
end

defmodule BezgelorWorld.Cinematic.ArkshipExileDepartureNW do
  @moduledoc "gc071 towards Northern Wilds (`ArkshipExileDeparture`)."
  use BezgelorWorld.Cinematic
  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ArkshipExileDeparture.build(viewer, "northern_wilds")
end

defmodule BezgelorWorld.Cinematic.ArkshipExileDepartureEG do
  @moduledoc "gc071 towards Everstar Grove (`ArkshipExileDeparture`)."
  use BezgelorWorld.Cinematic
  @impl true
  def build(viewer), do: BezgelorWorld.Cinematic.ArkshipExileDeparture.build(viewer, "everstar_grove")
end
