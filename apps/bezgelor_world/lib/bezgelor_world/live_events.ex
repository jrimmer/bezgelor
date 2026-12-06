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
  Live events (holidays): which exist, and which are on (docs/design/live-events.md).

  An event is defined by `apps/bezgelor_data/priv/data/designed_live_events.json`: an id, the client's
  LiveEvent and PublicEvent rows, the worlds only it opens, and its vendor and store tags (none
  read yet). Its open-world units are in `designed_live_event_spawns.json`, by event id.

  "Is event X on now?" is `active?/1`; everything of an event asks it. The answer has two layers:

    * the **scheduled** set: `config :bezgelor_world, :live_events` (`LIVE_EVENTS` in a release),
      none by default. A calendar of dates drives this layer with `schedule/1`; there is none yet.
    * a **GM override** (`override/2`, `/c holiday <id> on|off|auto`): on or off whatever is
      scheduled, until the server restarts.

  A change takes effect at once: the open worlds put up or take down the event's units
  (`BezgelorWorld.Zone.LiveEventHooks`), players are told (ServerPublicEventTriggerUiUpdates, which
  is also sent at login), and the instances of a closed event's worlds send their players back to
  where they came from.

  require Logger

  alias BezgelorProtocol.{Connection, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerPublicEventTriggerUiUpdates
  alias BezgelorWorld.{DesignedSpawns, Instances, WorldManager}
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @compile {:no_warn_undefined, [BezgelorProtocol.Connection]}

  @events_file "designed_live_events.json"
  @spawns_file "designed_live_event_spawns.json"

  @type id :: String.t()
  @type definition :: %{
          id: id(),
          name: String.t(),
          live_event_id: non_neg_integer(),
          public_event_ids: [non_neg_integer()],
          world_ids: [non_neg_integer()],
          vendor_tags: [String.t()],
          store_tags: [String.t()]
        }
  @type override :: :on | :off | :auto

  # -- definitions ----------------------------------------------------------------------

  @doc "Every event the server knows."
  @spec definitions() :: [definition()]
  def definitions, do: data().events

  @doc "The event `id`, or nil."
  @spec get(id()) :: definition() | nil
  def get(id), do: Enum.find(definitions(), &(&1.id == id))

  # -- is it on -------------------------------------------------------------------------

  @doc "Is event `id` on now? False for an unknown id."
  @spec active?(id()) :: boolean()
  def active?(id) do
    case overrides()[id] do
      :on -> get(id) != nil
      :off -> false
      nil -> id in scheduled() and get(id) != nil

  @doc "The ids of the events that are on, in definition order."
  @spec active() :: [id()]
  def active, do: for(%{id: id} <- definitions(), active?(id), do: id)

  @doc "The scheduled set: configuration, or what a calendar last passed to `schedule/1`."
  @spec scheduled() :: [id()]
  def scheduled, do: Application.get_env(:bezgelor_world, :live_events, [])

  @doc "The GM overrides in force, `%{id => :on | :off}`."
  @spec overrides() :: %{id() => :on | :off}
  def overrides, do: Application.get_env(:bezgelor_world, :live_event_overrides, %{})

  @doc "May players be in `world_id`: false only for a world of events none of which is on."
  @spec world_open?(non_neg_integer()) :: boolean()
  def world_open?(world_id) do
    case Enum.filter(definitions(), &(world_id in &1.world_ids)) do
      [] -> true
      owners -> Enum.any?(owners, &active?(&1.id))

  # -- changes --------------------------------------------------------------------------

  @doc "Replace the scheduled set (what a calendar of dates would call)."
  @spec schedule([id()]) :: :ok
  def schedule(ids) when is_list(ids) do
    change(fn -> Application.put_env(:bezgelor_world, :live_events, ids) end)

  @doc "Force event `id` on or off, or give it back to the schedule (`:auto`)."
  @spec override(id(), override()) :: :ok | {:error, :unknown_event}
  def override(id, mode) when mode in [:on, :off, :auto] do
    if get(id) do
      overrides =
        if mode == :auto,
          do: Map.delete(overrides(), id),
          else: Map.put(overrides(), id, mode)

      change(fn -> Application.put_env(:bezgelor_world, :live_event_overrides, overrides) end)
      {:error, :unknown_event}

  defp change(fun) do
    before = active()
    fun.()
    now = active()

    for id <- now -- before, do: changed(get(id), true)
    for id <- before -- now, do: changed(get(id), false)
    :ok

  defp changed(event, on?) do
    Logger.info("[LiveEvent] #{event.id} is now #{if on?, do: "on", else: "off"}")

    for session <- Map.values(WorldManager.list_sessions()) do
      send_updates(session.connection_pid, event, on?)

    for {_world_id, _instance_id, pid} <- InstanceSupervisor.list_instances() do
      Instance.live_events_changed(pid)

    unless on?, do: close(event)

  # The instances of the event's worlds: everyone in them goes back where they came from.
  defp close(event) do
    for %{world_id: world_id, instance_id: instance_id} <- Instances.list(),
        world_id in event.world_ids,
        not world_open?(world_id) do
      Instances.force_reset({world_id, instance_id})

  # -- players --------------------------------------------------------------------------

  @doc "A character logged in: light the events that are on (ServerPublicEventTriggerUiUpdates)."
  @spec login(pid()) :: :ok
  def login(connection) when is_pid(connection) do
    for id <- active(), do: send_updates(connection, get(id), true)
    :ok

  defp send_updates(connection, event, on?) when is_pid(connection) do
    for public_event_id <- event.public_event_ids do
      packet = %ServerPublicEventTriggerUiUpdates{event_id: public_event_id, start: on?}
      {:ok, writer} = ServerPublicEventTriggerUiUpdates.write(packet, PacketWriter.new())

      Connection.send_packet(
        connection,
        ServerPublicEventTriggerUiUpdates.opcode(),
        PacketWriter.to_binary(writer)
      )

  defp send_updates(_connection, _event, _on?), do: :ok

  # -- spawns ---------------------------------------------------------------------------

  @doc """
  The units of the events that are on in `world_id`, as spawn definitions
  (`BezgelorWorld.DesignedSpawns`), each marked `live_event: {event id, index}`.
  @spec spawn_defs(non_neg_integer()) :: [map()]
  def spawn_defs(world_id) do
    for id <- active(),
        def <- get_in(data().spawns, [id, world_id]) || [],
        do: def

  @doc "Say at boot what is on, and which scheduled ids no event has."
  @spec announce() :: :ok
  def announce do
    case scheduled() -- Enum.map(definitions(), & &1.id) do
      [] ->
        :ok

      unknown ->
        Logger.warning("[LiveEvent] LIVE_EVENTS names unknown events: #{inspect(unknown)}")

    Logger.info("[LiveEvent] on: #{inspect(active())}")

  # -- data -----------------------------------------------------------------------------

  defp data do
    case :persistent_term.get({__MODULE__, :data}, nil) do
        data = %{events: load_events(), spawns: load_spawns()}
        :persistent_term.put({__MODULE__, :data}, data)
        data

      data ->
        data

  defp load_events do
    for e <- read(@events_file)["events"] || [] do
      %{
        id: e["id"],
        name: e["name"],
        live_event_id: e["live_event_id"],
        public_event_ids: e["public_event_ids"] || [],
        world_ids: e["world_ids"] || [],
        vendor_tags: e["vendor_tags"] || [],
        store_tags: e["store_tags"] || []

  # %{event id => %{world id => [spawn definition]}}
    for {id, doc} <- read(@spawns_file)["events"] || %{}, into: %{} do
      indexed =
        doc
        |> DesignedSpawns.parse()
        |> Map.new(fn {world_id, defs} ->
          {world_id, Enum.with_index(defs, &Map.put(&1, :live_event, {id, &2}))}
        end)

      {id, indexed}

  defp read(file) do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> file)

      json
      error ->
        Logger.warning("[LiveEvent] #{file} not read: #{inspect(error)}")
        %{}
