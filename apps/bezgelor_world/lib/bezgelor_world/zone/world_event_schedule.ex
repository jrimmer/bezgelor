defmodule BezgelorWorld.Zone.WorldEventSchedule do
  @moduledoc """
  When each world event (and schedule: they share ids) runs, by world
  (`priv/data/world_event_schedules.json`): `[%{id, worlds, duration_ms, period_ms}]`, or
  `always: true` for an event that runs whenever a player is there.

    * an `always` event is on from the start;
    * a timed one starts at a random point of its period, runs `duration_ms`, and starts again
      `period_ms` after its last start;
    * a pulse (`duration_ms` 0) turns on and straight off again every `period_ms`.

  The zone instance turns them on and off (`Instance.set_world_event/3`), which tells the
  players there (ServerWorldEventState).
  """

  @file_name "world_event_schedules.json"

  @doc "The schedule rows of world `world_id`."
  @spec for_world(non_neg_integer()) :: [map()]
  def for_world(world_id), do: Enum.filter(rows(), &(world_id in &1.worlds))

  @doc """
  What to do when the instance of `world_id` starts: `{always_on_ids, [{delay_ms, id}]}`, the events
  that run from the start and the first start of each timed one.
  """
  @spec start(non_neg_integer()) :: {[non_neg_integer()], [{non_neg_integer(), non_neg_integer()}]}
  def start(world_id) do
    rows = for_world(world_id)

    {for(%{always: true, id: id} <- rows, do: id),
     for(%{period_ms: p, id: id} <- rows, p > 0, do: {:rand.uniform(p) - 1, id})}
  end

  @doc "Event `id` starts in world `world_id`: `{duration_ms, period_ms}`, or nil when it has no timing."
  @spec timing(non_neg_integer(), non_neg_integer()) :: {non_neg_integer(), pos_integer()} | nil
  def timing(world_id, id) do
    case Enum.find(for_world(world_id), &(&1.id == id)) do
      %{duration_ms: d, period_ms: p} when p > 0 -> {d, p}
      _ -> nil
    end
  end

  defp rows do
    case :persistent_term.get({__MODULE__, :rows}, nil) do
      nil ->
        rows = load()
        :persistent_term.put({__MODULE__, :rows}, rows)
        rows

      rows ->
        rows
    end
  end

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, list} when is_list(list) <- Jason.decode(body) do
      for r <- list do
        %{
          id: r["id"],
          worlds: r["worlds"] || [],
          always: r["always"] == true,
          duration_ms: r["duration_ms"] || 0,
          period_ms: r["period_ms"] || 0
        }
      end
    else
      _ -> []
    end
  end
end
