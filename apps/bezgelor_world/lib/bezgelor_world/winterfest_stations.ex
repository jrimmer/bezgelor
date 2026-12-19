defmodule BezgelorWorld.WinterfestStations do
  @moduledoc """
  The three Winterfest SuperMall stations this server builds (public event 679, world 3094):
  BATTERIES NOT INCLUDED, BOGO and CHAIN STORE.

  Their data is `apps/bezgelor_data/priv/data/designed_public_event_stations.json`: the event's lines for
  their objectives (`alongside`, `succeed_with`, `may_fail`, `not_required`, `abilities`, merged
  into event 679 by `PublicEvent.Definitions`), the units each station places, and the rules the
  stores play. Every record carries its `provenance` and `basis`; what is ours is listed in
  `docs/design/designed-values.md`, "The Winterfest mall stations".

  * **BATTERIES NOT INCLUDED** (4581, 22 toybots): the toybots stand disenergized. The station's
    ability (Spell4 80344, the client's Recharging Beam) is in the definition's `abilities`; a cast
    of it on a toybot credits 4581, and the spell's own proxy (77291 -> 77311) gives the toybot its
    recharged look. Nothing here has to run for it.
  * **BOGO** (4475, 10 pairs): a board of face-down gifts; two of one kind match, two of different
    kinds turn back (`Scripts.Winterfest.Bogo`).
  * **CHAIN STORE** (4479, 14 trinkets): a trinket is collected by using it (the definition credits
    4479 for the client's collect spell 83653); a player caught by a sweeping chain fails 4540 and
    the store's attempt with it (`Scripts.Winterfest.ChainStore`).

  The units are placed with the instance's spawns (`Zone.InstanceHooks.load_spawns/1`), so a run of
  the mall has them wherever its instance document comes from.
  """

  require Logger

  @file_name "designed_public_event_stations.json"
  @event 679

  @doc "The public event."
  def event, do: @event

  @doc "A station's data (with its `basis`), by key (`:batteries`, `:bogo`, `:chain_store`)."
  @spec station(atom()) :: map() | nil
  def station(key), do: Map.get(stations(), key)

  @doc "Every station's data, by key."
  @spec stations() :: %{atom() => map()}
  def stations do
    case :persistent_term.get({__MODULE__, :stations}, nil) do
      nil ->
        stations = load()
        :persistent_term.put({__MODULE__, :stations}, stations)
        stations

      stations ->
        stations
    end
  end

  @doc "Read the file again (tests, the portal's reload)."
  def reload do
    :persistent_term.erase({__MODULE__, :stations})
    stations()
  end

  @doc """
  The units the stations place in `world_id`, as spawn definitions (`Zone.Creatures.load_spawns/2`):
  every station's `spawns`, placed at its position.
  """
  @spec spawn_defs(non_neg_integer()) :: [map()]
  def spawn_defs(world_id) do
    for key <- Map.keys(stations()),
        station = station(key),
        station[:world_id] == world_id,
        s <- station[:spawns] || [],
        do: spawn_def(key, s)
  end

  defp spawn_def(key, s) do
    [x, y, z] = s["position"]

    %{
      creature_id: s["creature_id"],
      position: [x / 1, y / 1, z / 1],
      rotation: [0.0, 0.0, 0.0],
      entity_type: s["entity_type"] || 0,
      display_info: 0,
      outfit_info: 0,
      respawn_time_ms: 0,
      stat_overrides: [],
      station: key,
      designed: true,
      label: "Winterfest SuperMall station #{key}"
    }
  end

  @doc "The units a station places: `[%{creature_id, position, entity_type}]`."
  @spec spawns(atom()) :: [map()]
  def spawns(key) do
    for s <- (station(key) || %{})[:spawns] || [] do
      [x, y, z] = s["position"]

      %{
        creature_id: s["creature_id"],
        position: {x / 1, y / 1, z / 1},
        entity_type: s["entity_type"] || 0
      }
    end
  end

  @doc "The Creature2 ids a station relies on: the units it places and the ones it counts or hits."
  @spec creature_ids(atom()) :: [non_neg_integer()]
  def creature_ids(key) do
    data = station(key) || %{}
    placed = Enum.map(Map.get(data, :spawns, []) || [], & &1["creature_id"])

    named =
      for field <- [:toybot, :board, :trinket, :chain_anchor, :chainbot],
          is_integer(data[field]),
          do: data[field]

    (placed ++ named ++ Map.values(Map.get(data, :gifts, %{}) || %{}))
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc "A station's centre of play, for scripts and tests."
  @spec center(atom()) :: {number(), number(), number()} | nil
  def center(key) do
    case Map.get(station(key) || %{}, :center) do
      [x, y, z] -> {x / 1, y / 1, z / 1}
      _ -> nil
    end
  end

  # -- reading ---------------------------------------------------------------------------

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      for {key, station} <- json["stations"] || %{}, into: %{} do
        {String.to_atom(key), atomize(station)}
      end
    else
      error ->
        Logger.warning("[Winterfest] #{@file_name} not read: #{inspect(error)}")
        %{}
    end
  end

  defp atomize(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {String.to_atom(k), nested(k, v)} end)

  defp nested("spawns", list) when is_list(list), do: list
  defp nested("center", list) when is_list(list), do: Enum.map(list, &(&1 / 1))
  defp nested(_key, %{} = map), do: atomize(map)
  defp nested(_key, value), do: value
end
