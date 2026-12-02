defmodule BezgelorProtocol.MovementCheck do
  @moduledoc """
  Server-side movement speed and distance checks (bez-6kch): each position a
  client sends (ClientEntityCommand SetPosition) is checked against how far the
  player could have moved since the last position the server accepted, with a
  distance budget (`BezgelorCore.MovementBudget`) that fills at the player's
  allowed speed.

  **The allowed speed** is `run_speed` times the player's MoveSpeedMultiplier
  (property 100: sprint, speed pads, slows; never below `min_speed_multiplier`),
  as the zone tells the connection whenever an aura changes it
  (`{:speed_property, property, value}`); mounted, also times `mount_factor` and
  the MountSpeedMultiplier (property 191, the riding spells); a ghost, times
  `ghost_factor`. All of it from `BezgelorProtocol.TrustChecks`.

  **What the server moves itself is not checked:**

    * the anchor is the position the connection holds (`session_data.entity`),
      which every server-driven move updates through
      `BezgelorProtocol.Handler.MovementHandler.apply_movement/3`: in-world
      teleports (and the client's stale packets until it acknowledges the control,
      `:relocating`), taxi and vehicle routes (whose client packets are ignored
      while `:taxi_flight` is set), world entry, and the zone's forced moves (Gate,
      knockbacks: `{:server_moved, position}`);
    * a ClientDash credits `dash_m` metres;
    * a change of the unit the player controls (death, resurrection, mounting:
      `{:control_unit, ...}`) lets the next position within `reanchor_ms` stand
      as it is;
    * a fall is free (only horizontal distance and rise count), and the budget
      holds `burst_s` seconds of movement plus `slack_m` for lag and jumps.

  **Modes:** `:off`; `:log` (the default) records each violation (the first of a
  session with its details, then a summary per `summary_every_ms`, and
  `[:bezgelor, :trust, :movement_violation]` for each) and changes nothing;
  `:reject` also refuses the position: it is neither applied nor relayed, and
  the client is put back at the last good position the way the server ends an
  in-world teleport (`BezgelorProtocol.Teleport.correction/3`: control removed,
  a server entity command with the position, control given back), its packets
  ignored until it acknowledges the control (0x0635).
  """

  require Logger

  alias BezgelorCore.MovementBudget
  alias BezgelorProtocol.{Teleport, TrustChecks}

  # UnitProperty2 MoveSpeedMultiplier and MountSpeedMultiplier.
  @move_speed 100
  @mount_speed 191

  @doc "The unit properties the zone reports to the connection for the check."
  @spec speed_properties() :: [non_neg_integer()]
  def speed_properties, do: [@move_speed, @mount_speed]

  @doc """
  Check the client's `position` for the connection's player: `{:ok, state}` to
  go on (also for a violation in `:log` mode) or `{:reject, state, packets}`:
  the packets put the player back at its last good position.
  """
  @spec check(map(), {number(), number(), number()} | nil) ::
          {:ok, map()} | {:reject, map(), [{atom(), binary()}]}
  def check(state, position, now \\ System.monotonic_time(:millisecond))

  def check(state, nil, _now), do: {:ok, state}

  def check(state, position, now) do
    config = TrustChecks.movement()
    session = state.session_data

    case {config.mode, session[:entity]} do
      {:off, _} -> {:ok, state}
      {_, %{position: {_, _, _} = anchor}} -> check(state, config, anchor, position, now)
      _ -> {:ok, state}
    end
  end

  defp check(state, config, anchor, position, now) do
    session = state.session_data
    speed = allowed_speed(session, config)
    limits = Map.take(config, [:tolerance, :burst_s, :slack_m])
    budget = session[:move_check] || MovementBudget.new(now, speed, limits)

    cond do
      # After a change of the controlled unit: the next position stands as it is.
      is_integer(budget[:reanchor_until]) and now <= budget.reanchor_until ->
        {:ok, put_budget(state, MovementBudget.new(now, speed, limits))}

      true ->
        distance = MovementBudget.distance(anchor, position)

        case MovementBudget.check(
               Map.delete(budget, :reanchor_until),
               distance,
               now,
               speed,
               limits
             ) do
          {:ok, budget} ->
            {:ok, put_budget(state, budget)}

          {:violation, budget, details} ->
            details = Map.merge(details, %{from: anchor, to: position, mode: config.mode})
            # A refused move spent nothing; one let through (:log) spent it all.
            budget =
              if config.mode == :reject, do: %{budget | budget: details.budget}, else: budget

            state = state |> put_budget(budget) |> violation(config, details, now)

            if config.mode == :reject,
              do: reject(state, anchor, now),
              else: {:ok, state}
        end
    end
  end

  @doc """
  The speed the player may move at now (m/s, before the tolerance), from the
  session's speed properties and what it controls.
  """
  @spec allowed_speed(map(), map()) :: float()
  def allowed_speed(session, config \\ TrustChecks.movement()) do
    multiplier = max(session[:move_speed_multiplier] || 1.0, config.min_speed_multiplier)
    base = config.run_speed * multiplier

    cond do
      session[:mount_guid] != nil ->
        base * config.mount_factor * max(session[:mount_speed_multiplier] || 1.0, 1.0)

      session[:control_guid] != nil ->
        base * config.ghost_factor

      true ->
        base
    end
  end

  @doc """
  A dash the zone accepted (the zone's `{:dash_granted}`, not the ClientDash itself:
  a refused dash grants nothing): the dash may move the player `dash_m` beyond the budget.
  """
  @spec dashed(map()) :: map()
  def dashed(state) do
    case state.session_data[:move_check] do
      %{} = budget ->
        limits = TrustChecks.movement()
        put_budget(state, MovementBudget.credit(budget, limits.dash_m, limits))

      _ ->
        state
    end
  end

  @doc """
  The unit the player controls changed (death, resurrection, a mount): the next
  position the client sends within `reanchor_ms` stands as it is.
  """
  @spec control_changed(map(), integer()) :: map()
  def control_changed(state, now \\ System.monotonic_time(:millisecond)) do
    budget = state.session_data[:move_check] || %{budget: 0.0, at: now, speed: 0.0}
    put_budget(state, Map.put(budget, :reanchor_until, now + TrustChecks.movement().reanchor_ms))
  end

  @doc "The zone changed one of the speed properties (`speed_properties/0`)."
  @spec speed_property(map(), non_neg_integer(), number()) :: map()
  def speed_property(state, @move_speed, value),
    do: put_in(state.session_data[:move_speed_multiplier], value / 1)

  def speed_property(state, @mount_speed, value),
    do: put_in(state.session_data[:mount_speed_multiplier], value / 1)

  def speed_property(state, _property, _value), do: state

  @doc "The session's violation count and the fastest one (m/s), or nil."
  @spec totals(map()) :: %{violations: non_neg_integer(), max_speed: float()} | nil
  def totals(session) do
    with %{total: total, max_speed: max_speed} <- session[:move_check_stats],
         do: %{violations: total, max_speed: max_speed}
  end

  @doc "Log the session's violations, if any (at logout)."
  @spec log_totals(map()) :: :ok
  def log_totals(session) do
    case totals(session) do
      %{violations: n, max_speed: max_speed} when n > 0 ->
        Logger.warning(
          "[MoveCheck] #{who(session)}: #{n} movement violations this session " <>
            "(fastest #{fmt(max_speed)} m/s)"
        )

      _ ->
        :ok
    end
  end

  defp put_budget(state, budget), do: put_in(state.session_data[:move_check], budget)

  defp violation(state, config, details, now) do
    session = state.session_data
    observed = observed_speed(details)

    stats =
      session[:move_check_stats] ||
        %{
          total: 0,
          pending: 0,
          logged_at: nil,
          max_speed: 0.0,
          pending_max: 0.0,
          pending_far: 0.0
        }

    stats = %{
      stats
      | total: stats.total + 1,
        pending: stats.pending + 1,
        max_speed: max(stats.max_speed, observed),
        pending_max: max(stats.pending_max, observed),
        pending_far: max(stats.pending_far, details.distance)
    }

    stats =
      cond do
        stats.logged_at == nil ->
          Logger.warning(
            "[MoveCheck] #{who(session)} moved #{fmt(details.distance)} m in #{details.elapsed_ms} ms " <>
              "(#{fmt(observed)} m/s; allowed #{fmt(details.speed)} m/s, budget #{fmt(details.budget)} m) " <>
              "from #{fmt(details.from)} to #{fmt(details.to)} in world #{session[:world_id]}; " <>
              action(config.mode)
          )

          %{stats | logged_at: now, pending: 0, pending_max: 0.0, pending_far: 0.0}

        now - stats.logged_at >= config.summary_every_ms ->
          Logger.warning(
            "[MoveCheck] #{who(session)}: #{stats.pending} movement violations in the last " <>
              "#{div(now - stats.logged_at, 1000)} s (fastest #{fmt(stats.pending_max)} m/s, longest " <>
              "#{fmt(stats.pending_far)} m in one move, allowed " <>
              "#{fmt(details.speed)} m/s; #{stats.total} this session); #{action(config.mode)}"
          )

          %{stats | logged_at: now, pending: 0, pending_max: 0.0, pending_far: 0.0}

        true ->
          stats
      end

    :telemetry.execute(
      [:bezgelor, :trust, :movement_violation],
      %{count: 1, distance: details.distance, speed: observed},
      %{
        mode: config.mode,
        world_id: session[:world_id],
        character_id: get_in(session, [:character, Access.key(:id)])
      }
    )

    put_in(state.session_data[:move_check_stats], stats)
  end

  # Put the player back where it last was: what ends an in-world teleport, with
  # the client's packets ignored until it acknowledges the control.
  defp reject(state, anchor, now) do
    session = state.session_data
    unit = session[:control_guid] || session[:entity_guid]
    rotation = get_in(session, [:entity, Access.key(:rotation)]) || {0.0, 0.0, 0.0}
    hold_until = now + Teleport.relocate_hold_ms()
    state = put_in(state.session_data[:relocating], hold_until)
    {:reject, state, Teleport.correction(unit, anchor, rotation)}
  end

  defp observed_speed(%{distance: d, elapsed_ms: ms}) when ms > 0, do: d * 1000 / ms
  defp observed_speed(%{distance: d}), do: d * 1000.0

  defp action(:reject), do: "put back"
  defp action(_), do: "allowed (log mode)"

  defp who(session) do
    name = session[:character_name] || get_in(session, [:character, Access.key(:name)])
    "#{name || "?"} (#{session[:entity_guid] || "?"})"
  end

  defp fmt({x, y, z}), do: "(#{fmt(x)}, #{fmt(y)}, #{fmt(z)})"
  defp fmt(n) when is_number(n), do: :erlang.float_to_binary(n / 1, decimals: 1)
end
