defmodule BezgelorWorld.LiveEvents do
  @moduledoc """
  Live events (the seasonal festivals of `LiveEvent.tbl`). The client counts a
  live event as running while the player is in a public event of type 16
  (LiveEvent) whose `liveEventIdLifetime` is that live event: its welcome
  window, event button and currency follow from it. So a running festival is:

    * `start_packets/1`: at every world entry, ServerPublicEventStart for the
      festival's public event, with the objective of the player's faction;
    * `spawns/1`: the units the festival adds to the open world
      (`priv/data/live_event_spawns.json`), with the zones' own spawns.

  Each festival runs every year between two dates (month, day), inclusive, and
  can be forced on or off: `config :bezgelor_world, :live_events,
  winterfest: :on | :off | :dates`.
  """

  alias BezgelorProtocol.Packets.World.ServerPublicEventStart

  @dominion 166

  @events %{
    winterfest: %{
      public_event: 671,
      objective: %{dominion: 4355, exile: 5205},
      from: {12, 1},
      to: {1, 6}
    }
  }

  @spawn_file "live_event_spawns.json"

  @doc "The festivals running on `date` (default today, UTC)."
  @spec active(Date.t()) :: [atom()]
  def active(date \\ Date.utc_today()), do: for({name, _} <- @events, active?(name, date), do: name)

  @doc "The LiveEvent ids running on `date`: each running festival's public event's `liveEventIdLifetime`."
  @spec active_ids(Date.t()) :: MapSet.t(non_neg_integer())
  def active_ids(date \\ Date.utc_today()) do
    for name <- active(date),
        {:ok, %{liveEventIdLifetime: id}} when is_integer(id) and id > 0 <-
          [BezgelorData.Store.get(:public_events, @events[name].public_event)],
        into: MapSet.new(),
        do: id
  end

  @doc "Whether festival `name` runs on `date`."
  @spec active?(atom(), Date.t()) :: boolean()
  def active?(name, date \\ Date.utc_today()) do
    case {Map.get(@events, name), mode(name)} do
      {nil, _} -> false
      {_, :on} -> true
      {_, :off} -> false
      {event, _} -> in_season?(event, date)
    end
  end

  defp mode(name), do: Application.get_env(:bezgelor_world, :live_events, []) |> Keyword.get(name, :dates)

  @doc false
  def in_season?(%{from: from, to: to}, date) do
    day = {date.month, date.day}
    if from <= to, do: day >= from and day <= to, else: day >= from or day <= to
  end

  @doc "ServerPublicEventStart of each running festival, for a player of `faction_id`."
  @spec start_packets(integer() | nil) :: [struct()]
  def start_packets(faction_id) do
    side = if faction_id == @dominion, do: :dominion, else: :exile

    for name <- active() do
      event = @events[name]

      %ServerPublicEventStart{
        event_id: event.public_event,
        objectives: [
          %{id: event.objective[side], status: %{status: :active, state: 3}}
        ]
      }
    end
  end

  @doc "The open-world units of the running festivals in `world_id` (spawn definitions)."
  @spec spawns(non_neg_integer()) :: [map()]
  def spawns(world_id) do
    if active() == [], do: [], else: Map.get(all_spawns(), world_id, [])
  end

  defp all_spawns do
    case :persistent_term.get({__MODULE__, :spawns}, nil) do
      nil ->
        spawns = load_spawns()
        :persistent_term.put({__MODULE__, :spawns}, spawns)
        spawns

      spawns ->
        spawns
    end
  end

  defp load_spawns do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @spawn_file)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      BezgelorWorld.DesignedSpawns.parse(json)
    else
      _ -> %{}
    end
  end
end
