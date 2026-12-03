defmodule BezgelorWorld.Cinematic.ProtostarHolidayIntro do
  @moduledoc """
  The Protostar Winterfest SuperMall arrival (world 3094): Phineas Rotostar
  welcomes the shoppers. Nine actors at the mall's stage (camera, Phineas,
  overlays, a Chua, a shopper, props, a bot, FX, lights), each with visual
  effect 45237; eight camera shots attached to the camera actor; ten subtitles
  (741162-741171); the player hidden from the start to 10.6 s and again from
  30.4 s, moved twice, with the mall's sound and voice effects on them
  (48767 / 48570 alternating, 21853, 48773). 39.1 s, cancellable.
  """
  use BezgelorWorld.Cinematic

  alias BezgelorProtocol.Packets.World

  @stage {464.316, -908.09, 278.191}
  @actors [70_627, 70_628, 70_629, 72_402, 72_404, 72_406, 72_467, 72_405, 72_403]
  @actor_visual 45_237

  @texts [
    {741_162, 2300, 5600},
    {741_163, 5700, 11_400},
    {741_164, 12_400, 16_900},
    {741_165, 17_000, 20_100},
    {741_166, 20_200, 21_200},
    {741_167, 21_300, 22_033},
    {741_168, 22_067, 25_933},
    {741_169, 25_967, 30_500},
    {741_170, 30_600, 33_900},
    {741_171, 34_000, 38_600}
  ]

  # {delay, attach id, transition type, start, mid, end}
  @shots [
    {0, 7, 0, 1500, 0, 1500},
    {10_567, 8, 3, 500, 200, 500},
    {17_133, 9, 0, 1500, 0, 1500},
    {20_200, 10, 0, 1500, 0, 1500},
    {21_300, 11, 0, 1500, 0, 1500},
    {22_067, 12, 0, 1500, 0, 1500},
    {25_967, 13, 0, 1500, 0, 1500},
    {30_400, 14, 0, 1500, 0, 1500}
  ]

  @flags [{0, 130_815}, {17_133, 262_143}, {21_300, 130_815}, {25_967, 262_143}, {30_400, 261_887}]

  @impl true
  def build(viewer) do
    c =
      new(duration: 39_133, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1000, 0, 1000))
      |> end_transition(transition(38_133, 0x0, 0))

    c =
      Enum.reduce(@actors, c, fn creature_id, c ->
        add_actor(c, actor(creature_id, 0x6, :math.pi(), @stage), [visual_effect(@actor_visual)])
      end)

    camera = get_actor(c, 70_627)

    c =
      Enum.reduce(@texts, c, fn {text, from, to}, c -> add_text(c, text, from, to) end)
      |> add_camera(
        Enum.reduce(@shots, [], fn {delay, attach, type, s, m, e}, cam ->
          cam |> camera_attach(camera, delay, attach) |> camera_transition(delay, type, s, m, e)
        end)
      )
      |> scale_transition(2, 1500, 0, 1500)

    add_keyframes(c, player_frames(viewer.guid))
  end

  # The player: hidden and shown, moved, and the mall's effects on them.
  defp player_frames(guid) do
    [a, b, c2, d, e] = for _ <- 1..5, do: next_id()

    [
      %World.ServerCinematicActorVisibility{delay: 10_567, unit_id: 0, hide: false},
      %World.ServerCinematicActorVisibility{delay: 30_400, unit_id: 0, hide: true},
      %World.ServerCinematic022B{},
      %World.ServerCinematicTransitionPosition{delay: 0, position: {503.976, -908.09, 405.014}},
      %World.ServerCinematicTransitionPosition{delay: 22_067, position: {203.344, -863.589, 258.242}}
    ] ++
      for({delay, flags} <- @flags, do: flags_keyframe(delay, flags)) ++
      [
        effect(a, 48_767, guid, 0),
        %World.ServerCinematicVisualEffectEnd{delay: 10_567, visual_effect_unique_id: a},
        effect(b, 48_570, guid, 10_567),
        %World.ServerCinematicVisualEffectEnd{delay: 21_300, visual_effect_unique_id: b},
        effect(c2, 48_767, guid, 21_300),
        %World.ServerCinematicVisualEffectEnd{delay: 25_967, visual_effect_unique_id: c2},
        effect(d, 48_570, guid, 25_967),
        %World.ServerCinematicVisualEffectEnd{delay: 30_367, visual_effect_unique_id: d},
        effect(e, 48_767, guid, 30_367),
        visual_effect(21_853, guid),
        visual_effect(48_773, guid)
      ]
  end

  defp effect(id, visual_effect_id, guid, delay),
    do: %World.ServerCinematicVisualEffectAdd{
      delay: delay,
      unit_id: guid,
      visual_effect_unique_id: id,
      visual_effect_id: visual_effect_id,
      position: {0.0, 0.0, 0.0},
      remove_on_camera_end: false
    }
end
