defmodule BezgelorWorld.Scripts.MakingContact do
  @moduledoc """
  Making Contact (quest 6969, Exile, level 10, Celestion): after meeting the Augmentation Avatar
  (objective 12715, index 3) the player has to kill the extractors that attack (12713, index 4). Nothing
  spawned the attackers, so the step could never be done and the Exile story stopped at level 10.

  What the client tables say:

    * 12713 is an ActivateEntity (5) of the Avatar (data 33183), count 1, whose reward pane is
      TargetGroup 3979 = the N22 Extractor 33184 alone (the quest's combat unit, level 10,
      faction 1180). A kill of a member of the objective's TargetGroup counts
      (`BezgelorWorld.Quest.ObjectiveRules`), so killing one extractor completes the step.
    * Its QuestDirection 169 points at WorldLocation2 25908, radius 15, in the chamber (WorldZone 376)
      between its entrance and the Avatar: where the fight is. The objective's text links
      WorldLocation2 26629, radius 35: the chamber itself.
    * The extractor is in no capture and no spawn file. Archived Jabbithole data has it in the
      Augmentation Chamber only, as a hostile level 10 minion that players killed (with drops), an
      objective of this quest.

  So, designed (docs/design/designed-values.md, Quests, "Making Contact attackers"): a wave of
  `wave_size/0` extractors appears around WorldLocation2 25908 when a player in the chamber has met the
  Avatar and not yet killed one, and attacks the nearest player. The same check runs on that step's
  objective update, on entering any zone, and every `check_ms/0`: a player who relogs, dies, leaves the
  chamber or was already stuck at the step finds a wave when they are in the chamber again. The wave
  leaves when no player is left in the chamber. Logs `[MakingContact]`.
  """
  use BezgelorWorld.Script, map: 51

  require Logger

  alias BezgelorWorld.Script.Context

  @quest 6969
  @meet_index 3
  @kill_index 4
  @extractor 33_184
  # WorldLocation2 26629 (the chamber the objective's text links): centre and radius.
  @chamber {2811.0, -1304.879, -1458.769}
  @chamber_radius 35.0
  # Around WorldLocation2 25908 (QuestDirection 169, radius 15: 2809.775, -1304.88, -1467.855), on the
  # floor the Avatar and the chamber pad stand on (y -1303.3): three points 6 m from its centre.
  @wave [
    {2809.8, -1303.3, -1461.9},
    {2815.0, -1303.3, -1470.9},
    {2804.6, -1303.3, -1470.9}
  ]
  @check_ms 3_000

  @doc "How many extractors attack."
  def wave_size, do: length(@wave)

  @doc "Where they appear."
  def wave_positions, do: @wave

  @doc "How often the chamber is checked (ms)."
  def check_ms, do: @check_ms

  @doc "The creature that attacks."
  def extractor, do: @extractor

  @doc """
  Is a player with this progress of quest 6969 (state, objective counts by index) at the step: the
  Avatar met (index 3) and no attacker killed yet (index 4)?
  """
  @spec at_step?(integer() | nil, list() | map() | nil) :: boolean()
  def at_step?(1, objectives) when is_list(objectives) or is_map(objectives),
    do: count(objectives, @meet_index) >= 1 and count(objectives, @kill_index) < 1

  def at_step?(_state, _objectives), do: false

  defp count(objectives, index) when is_list(objectives), do: Enum.at(objectives, index) || 0
  defp count(objectives, index) when is_map(objectives), do: Map.get(objectives, index) || 0

  @impl true
  def on_load(_ctx), do: {[{:timer, :check, @check_ms}], %{}}

  @impl true
  def on_timer(:check, _data, ctx), do: check(ctx) ++ [{:timer, :check, @check_ms}]
  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_objective_update(_player, @quest, @meet_index, _progress, ctx), do: check(ctx)
  def on_objective_update(_player, _quest, _index, _progress, _ctx), do: :ok

  @impl true
  def on_enter_zone(_player, _world_zone_id, ctx), do: check(ctx)

  @doc false
  # A wave when a player at the step is in the chamber and none of the extractors is alive there; the
  # live ones leave when nobody is in the chamber.
  def check(ctx) do
    inside = Context.players_in_range(ctx, @chamber, @chamber_radius)
    alive = for c <- Context.creatures(ctx, @extractor), in_chamber?(c.position), do: c

    cond do
      inside == [] and alive != [] -> [{:despawn, {:alive, {:creature_id, @extractor}}}]
      alive == [] -> inside |> Enum.find(&needs_wave?(ctx, &1)) |> wave()
      true -> []
    end
  end

  defp wave(nil), do: []

  defp wave(player) do
    Logger.info(
      "[MakingContact] the extractors attack #{player.name} in the Augmentation Chamber",
      character_id: player.character_id
    )

    for position <- @wave,
        do: {:spawn, @extractor, position, %{tag: :attackers, aggro: true, yaw: 0.0}}
  end

  defp needs_wave?(ctx, player),
    do:
      at_step?(
        Context.quest_state(ctx, player.guid, @quest),
        Context.quest_objectives(ctx, player.guid, @quest)
      )

  defp in_chamber?(position), do: Context.distance(position, @chamber) <= @chamber_radius
end
