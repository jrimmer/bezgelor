defmodule BezgelorWorld.Scripts.SpatialAnomaly do
  @moduledoc """
  "Spatial Anomaly" (quest 4526, Northern Wilds): the anomaly (Creature2 12535) floats from the
  ship wreckage near Settler's Reach up a cliff to the Eldan statue (Spline2 3377, 47 m higher;
  `BezgelorWorld.Scripts.Escorts` flies it for "Follow the Spatial Anomaly and attempt to catch
  it", 6165). Nothing let a player follow it up: "walk through the green residue the anomaly
  leaves, it boosts your jump for a while" (a walkthrough of the zone's quests).

    * The green residue ("Residual Anomaly Effect", 14014, "Q3884 - Residual Anomaly Effect -
      Green - Northern Wilds - Scientist Sub-Mission", a model with no spell) lies along the
      anomaly's way, and a player who has investigated the wreckage (6164) and has not caught the
      anomaly yet gets "Gravitational Damping - Q3884" (25466: jump height x10, falling damage
      x0.1, 16 s) on walking into a patch: again at each patch.
    * Once the anomaly is caught (the quest Achieved or Completed) the player gets "Northern
      Wilds - Q4526" (79423: no falling damage and a slower fall, 10 s): "do not hesitate to jump
      straight down, the anomaly cancels the falling damage for a while" (the same walkthrough).

  **Guess** (docs/design/designed-values.md, "Spatial Anomaly"): no capture has the residue, so
  it lies at the spline's nodes `residue_nodes/0` (from the start to the foot of the cliff, then
  up to the top), `drop/0` under each, and a player is in a patch within `patch_range/0` of it;
  everybody sees the patches. Tuned in the game on a NexusForever server. Logs `[Anomaly]`.
  """
  use BezgelorWorld.Script, map: [426]

  require Logger

  alias BezgelorWorld.Script.Context

  @quest 4526
  @residue 14_014
  @spline 3377
  @jump_boost 25_466
  @fall_protection 79_423
  @accepted 1
  @achieved 2
  @completed 3

  @residue_nodes [2, 4, 6, 8, 10, 12, 13, 14, 16, 18, 20, 21, 22, 24]
  @drop 1.2
  @patch_range 4.0
  @tick_ms 500

  @doc "The nodes of Spline2 3377 that have residue."
  def residue_nodes, do: @residue_nodes
  @doc "How far under its node a patch lies (units)."
  def drop, do: @drop
  @doc "How close to a patch a player walks through it (units)."
  def patch_range, do: @patch_range

  @doc "Where the patches lie."
  def patches do
    nodes = BezgelorData.Store.get_spline_nodes(@spline)

    for i <- @residue_nodes,
        node = Enum.at(nodes, i),
        node != nil,
        do: {node.position0, node.position1 - @drop, node.position2}
  end

  @impl true
  def on_load(_ctx) do
    patches = patches()
    spawns = for p <- patches, do: {:spawn, @residue, p, %{tag: :residue}}
    {spawns ++ [{:timer, :tick, @tick_ms}], %{patches: patches, inside: %{}}}
  end

  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    {actions, inside} =
      Enum.reduce(Context.players(ctx), {[], %{}}, fn p, {acc, inside} ->
        now_in = if follows?(ctx, p.guid), do: patch_at(s.patches, p.position), else: nil
        was_in = Map.get(s.inside, p.guid)
        inside = if now_in, do: Map.put(inside, p.guid, now_in), else: inside

        if now_in && now_in != was_in do
          Logger.debug("[Anomaly] #{p.name} walks through residue #{now_in}")

          {[{:remove_aura, p.guid, @jump_boost}, {:apply_aura, p.guid, @jump_boost} | acc],
           inside}
        else
          {acc, inside}
        end
      end)

    {Enum.reverse(actions) ++ [{:timer, :tick, @tick_ms}], %{s | inside: inside}}
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_quest_state_change(%{guid: guid}, @quest, new, old, _ctx)
      when new in [@achieved, @completed] and old not in [@achieved, @completed],
      do: [{:remove_aura, guid, @fall_protection}, {:apply_aura, guid, @fall_protection}]

  def on_quest_state_change(_player, _quest, _new, _old, _ctx), do: :ok

  defp follows?(ctx, guid),
    do:
      following?(
        Context.quest_state(ctx, guid, @quest),
        Context.quest_objectives(ctx, guid, @quest)
      )

  @doc """
  Whether a player with the quest in `state` and `objectives` follows the anomaly: on the quest
  (Accepted), the wreckage investigated (its first objective), the anomaly not caught yet.
  """
  def following?(@accepted, [investigated | _])
      when is_integer(investigated) and investigated > 0, do: true

  def following?(_state, _objectives), do: false

  defp patch_at(patches, position) do
    patches
    |> Enum.with_index()
    |> Enum.find_value(fn {p, i} -> if Context.distance(p, position) <= @patch_range, do: i end)
  end
end
