defmodule BezgelorWorld.Zone.PlayerHazards do
  @moduledoc """
  Hazards a player gets from spells: HazardEnable (86) adds one while its aura lasts, HazardSuspend (88)
  stops its meter while it lasts, HazardModify (87) moves its meter by an amount (once, or every tick).

  Each enabled hazard keeps a meter, updated once a second here:
    * it moves by the row's meterChangeRate a second (hazard type 4: GameFormula 442 dataint0, 500 by
      default, times 0.001, negative with flag 1), unless suspended, and stays within 0 and the row's
      maximum (meterMaxValue, less minDistanceToUnit with flag 4);
    * a hazard with flag 1 starts full (a supply that runs down: Clean Air, a flashlight battery), the
      others empty;
    * rising past meterThreshold00..02 (percent of the maximum) casts spell4IdThresholdProc00..02 on the
      player;
    * while the meter sits at its harmful end (full for a rising meter, empty for a falling one),
      spell4IdDamage is cast on the player each second.

  The player is sent ServerHazardList (the whole list) and ServerHazardAction (what changed) when a
  hazard comes, goes or its meter moves; `info.hazards` (prerequisites 111, 112, 113) follows.
  """

  alias BezgelorData.Store
  alias BezgelorProtocol.Packets.World.{ServerHazardAction, ServerHazardList}

  @type_rate_formula 4

  @doc """
  One second of hazards for a player: `{info, packets, casts}` where packets go to the player and casts
  are Spell4 ids to cast on the player.
  """
  @spec tick(map(), [map()], integer()) :: {map(), list(), [non_neg_integer()]}
  def tick(info, auras, now) do
    enabled = for(%{hazard_enable: id} <- auras, is_integer(id), into: MapSet.new(), do: id)
    suspended = for(%{hazard_suspend: id} <- auras, is_integer(id), into: MapSet.new(), do: id)
    current = Map.get(info, :spell_hazards, %{})

    {hazards, actions} =
      Enum.reduce(MapSet.union(enabled, MapSet.new(Map.keys(current))), {%{}, []}, fn id, {acc, actions} ->
        case {MapSet.member?(enabled, id), Map.get(current, id), row(id)} do
          {false, _, _} -> {acc, [{id, :removed} | actions]}
          {true, _, nil} -> {acc, actions}
          {true, nil, row} -> {Map.put(acc, id, new(row)), [{id, :enabled} | actions]}
          {true, h, _row} -> {Map.put(acc, id, h), actions}
        end
      end)

    {hazards, casts, moved} =
      Enum.reduce(hazards, {hazards, [], []}, fn {id, h}, {acc, casts, moved} ->
        if MapSet.member?(suspended, id) do
          {acc, casts, moved}
        else
          meter = clamp(h.meter + h.rate, h.max)
          crossed = for {t, spell} <- h.thresholds, h.meter < t and meter >= t and spell > 0, do: spell
          harm = if harmful?(meter, h) and h.damage > 0, do: [h.damage], else: []
          moved = if meter != h.meter, do: [id | moved], else: moved
          {Map.put(acc, id, %{h | meter: meter}), casts ++ crossed ++ harm, moved}
        end
      end)

    actions = actions ++ for(id <- moved, not List.keymember?(actions, id, 0), do: {id, :updated})
    info = info |> Map.put(:spell_hazards, hazards) |> Map.update(:hazards, facts(hazards), &Map.merge(drop(&1, actions), facts(hazards)))
    _ = now
    {info, packets(hazards, actions), casts}
  end

  @doc "HazardModify: move hazard `id`'s meter by `delta` (nothing when the player does not have it)."
  @spec modify(map(), non_neg_integer(), number()) :: map()
  def modify(info, id, delta) do
    case get_in(info, [Access.key(:spell_hazards, %{}), id]) do
      %{} = h -> put_in(info, [:spell_hazards, id], %{h | meter: clamp(h.meter + delta, h.max)})
      _ -> info
    end
  end

  defp row(id) do
    case Store.get_hazard(id) do
      {:ok, row} -> row
      _ -> nil
    end
  end

  defp new(row) do
    flags = Map.get(row, :flags) || 0
    max = (Map.get(row, :meterMaxValue) || 0) * 1.0
    max = if Bitwise.band(flags, 4) != 0, do: max - (Map.get(row, :minDistanceToUnit) || 0.0), else: max

    rate =
      if Map.get(row, :hazardTypeEnum) == @type_rate_formula and (Map.get(row, :meterChangeRate) || 0.0) != 0.0 do
        base =
          case Store.get_game_formula(442) do
            {:ok, %{dataint0: n}} when is_integer(n) -> n
            _ -> 500
          end

        base * 0.001 * if(Bitwise.band(flags, 1) != 0, do: -1.0, else: 1.0)
      else
        (Map.get(row, :meterChangeRate) || 0.0) * 1.0
      end

    thresholds =
      for i <- 0..2,
          t = Map.get(row, :"meterThreshold0#{i}") || 0.0,
          t > 0,
          do: {t * max / 100.0, Map.get(row, :"spell4IdThresholdProc0#{i}") || 0}

    %{
      id: row.id,
      type: Map.get(row, :hazardTypeEnum) || 0,
      meter: if(Bitwise.band(flags, 1) != 0, do: max, else: 0.0),
      max: max,
      rate: rate,
      thresholds: thresholds,
      damage: Map.get(row, :spell4IdDamage) || 0,
      tooltip: Map.get(row, :localizedTextIdTooltip) || 0
    }
  end

  defp clamp(v, max), do: v |> max(0.0) |> min(max)

  defp harmful?(meter, %{rate: rate, max: max}) when rate > 0, do: meter >= max
  defp harmful?(meter, %{rate: rate}) when rate < 0, do: meter <= 0.0
  defp harmful?(_meter, _h), do: false

  defp facts(hazards), do: Map.new(hazards, fn {id, h} -> {id, %{shown: true, meter: h.meter, max: h.max}} end)

  defp drop(hazards, actions), do: Map.drop(hazards, for({id, :removed} <- actions, do: id))

  defp packets(_hazards, []), do: []

  defp packets(hazards, actions) do
    list = %ServerHazardList{
      hazards: for({_id, h} <- hazards, do: %{id: h.id, type: h.type, meter: h.meter, max: h.max, tooltip: h.tooltip})
    }

    [list | for({id, action} <- actions, do: %ServerHazardAction{id: id, action: action})]
  end
end
