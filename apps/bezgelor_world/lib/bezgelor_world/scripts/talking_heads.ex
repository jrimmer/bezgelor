defmodule BezgelorWorld.Scripts.TalkingHeads do
  @moduledoc """
  Plays a world's communicator talking heads when the data says
  (`BezgelorWorld.TalkingHeads`, `talking_heads.json`). Bound by
  `BezgelorWorld.Script.Registry` to every world the data names, beside the
  world's own map scripts, so an instance script needs no change to get its
  lines.

  Arrivals (`enter`, `zone`, `near`) play to the arriving player once per
  character and instance; everything else plays to every player in the
  instance, an `objective` trigger once per instance (an objective reports
  itself active again with each bit of progress). `near` triggers are checked
  every second.
  """
  use BezgelorWorld.Script

  alias BezgelorWorld.TalkingHeads

  # How often players are checked against the `near` triggers.
  @near_ms 1_000

  @impl true
  def on_load(ctx) do
    triggers = TalkingHeads.for_world(args(ctx)[:world_id])
    near? = Enum.any?(triggers, &(&1["on"] == "near"))

    {if(near?, do: [{:timer, :near, @near_ms}], else: []),
     %{triggers: triggers, seen: MapSet.new()}}
  end

  # A player came within a `near` trigger's radius (once per character).
  @impl true
  def on_timer(:near, _data, ctx) do
    {actions, s} =
      Enum.reduce(BezgelorWorld.Script.Context.players(ctx), {[], state(ctx)}, fn player,
                                                                                  {actions, s} ->
        {more, s} = arrival_with(player, {:near, player.position}, s)
        {actions ++ more, s}
      end)

    {actions ++ [{:timer, :near, @near_ms}], s}
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_add_to_map(%{type: :player} = player, ctx), do: arrival(player, :enter, ctx)
  def on_add_to_map(_entity, _ctx), do: :ok

  @impl true
  def on_enter_zone(player, world_zone_id, ctx), do: arrival(player, {:zone, world_zone_id}, ctx)

  @impl true
  def on_unit_death(%{type: :player}, _killer, ctx), do: everyone(:player_death, ctx)

  def on_unit_death(%{creature_id: id}, _killer, ctx) when is_integer(id),
    do: everyone({:unit_death, id}, ctx)

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  @impl true
  def on_public_event_objective(_event_id, objective_id, status, _count, ctx)
      when status in [:active, :succeeded],
      do: everyone_once({:objective, objective_id, status}, ctx)

  def on_public_event_objective(_event_id, _objective_id, _status, _count, _ctx), do: :ok

  @impl true
  def on_public_event_finish(event_id, result, ctx) do
    event = BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[event_id]
    medal = if event && result == :success, do: BezgelorWorld.PublicEvent.medal_tier(event, 0)
    everyone({:event_finish, event_id, result, medal}, ctx)
  end

  # -- helpers -------------------------------------------------------------------------

  defp arrival(player, event, ctx), do: arrival_with(player, event, state(ctx))

  defp arrival_with(%{guid: guid} = player, event, s) do
    who = player[:character_id] || guid

    {actions, seen} =
      s.triggers
      |> TalkingHeads.matching(event)
      |> Enum.reduce({[], s.seen}, fn t, {actions, seen} ->
        key = {who, t["id"] || t}

        if MapSet.member?(seen, key),
          do: {actions, seen},
          else: {actions ++ [{:talking_head, guid, TalkingHeads.spec(t)}], MapSet.put(seen, key)}
      end)

    {actions, %{s | seen: seen}}
  end

  defp arrival_with(_player, _event, s), do: {[], s}

  defp everyone(event, ctx) do
    for t <- TalkingHeads.matching(state(ctx).triggers, event),
        do: {:talking_head, :players, TalkingHeads.spec(t)}
  end

  # To every player, but each trigger only once in the instance.
  defp everyone_once(event, ctx) do
    s = state(ctx)

    {actions, seen} =
      s.triggers
      |> TalkingHeads.matching(event)
      |> Enum.reduce({[], s.seen}, fn t, {actions, seen} ->
        key = {:instance, t["id"] || t}

        if MapSet.member?(seen, key),
          do: {actions, seen},
          else:
            {actions ++ [{:talking_head, :players, TalkingHeads.spec(t)}], MapSet.put(seen, key)}
      end)

    {actions, %{s | seen: seen}}
  end
end
