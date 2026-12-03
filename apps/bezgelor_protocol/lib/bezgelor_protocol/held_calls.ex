defmodule BezgelorProtocol.HeldCalls do
  @moduledoc """
  Communicator calls (ServerCommunicatorMessage) held back after an in-world teleport until the
  client knows where it is.

  A teleport within the open world (`BezgelorProtocol.Teleport`, the loading-screen move) puts the
  player at the destination on the server at once, and the server works out the zone there
  (`BezgelorProtocol.WorldZone`): the zone instance rings the server-started calls of the new zone
  (`BezgelorWorld.Zone.PlayerQuests.zone_entered/4`) before the client has moved. The client
  re-checks a call's conditions when it arrives (`check_conditions`), the row's WorldZone among them,
  against the zone it is in, and drops a call for a zone it has not reached yet. The call rings once
  per stay, so it never came again: "Automated Repairs" (5860, call 2596 for Security Hub Sigma
  1310) was rung on the Elder Vault teleporter pad, 3 ms before the move, and the client reported
  zone 1310 200 ms later (players' reports 297, 403, 517, 518; 29 of the 34 characters who did
  "Seizing Control" on 1.1.0 and 1.1.1 never got the quest, all 7 before did).

  So, after an in-world teleport (`start/2`), the calls the connection is asked to send wait until
  the client reports the zone the server has it in (ClientZoneChange, `zone_reported/2`), or until
  `hold_ms/0` has passed (a teleport that leaves the client's zone as it was gets no report). The
  hold is ours, docs/design/designed-values.md ("Communicator").
  """

  @opcode :server_communicator_message

  @doc """
  How long calls wait for the client's zone report after an in-world teleport, at most (ms;
  `config :bezgelor_world, :relocate_call_hold_ms`).
  """
  @spec hold_ms() :: non_neg_integer()
  def hold_ms, do: Application.get_env(:bezgelor_world, :relocate_call_hold_ms, 5_000)

  @doc "An in-world teleport: hold the calls from now until the client reports its zone, or `hold_ms/0`."
  @spec start(map(), integer()) :: map()
  def start(session, now \\ now()), do: Map.put(session, :calls_held_until, now + hold_ms())

  @doc """
  The connection is asked to send `opcode`/`payload`: `{:hold, session, first?}` when it is a call
  to hold (`first?`: the first one held since the teleport, so the caller arms the release timer),
  else `:send`.
  """
  @spec hold(map(), atom(), binary(), integer()) :: {:hold, map(), boolean()} | :send
  def hold(session, opcode, payload, now \\ now())

  def hold(session, @opcode, payload, now) do
    if holding?(session, now) do
      held = Map.get(session, :held_calls, [])
      {:hold, Map.put(session, :held_calls, held ++ [{@opcode, payload}]), held == []}
    else
      :send
    end
  end

  def hold(_session, _opcode, _payload, _now), do: :send

  @doc "Are calls held now (an in-world teleport the client has not confirmed yet)?"
  @spec holding?(map(), integer()) :: boolean()
  def holding?(session, now \\ now()) do
    case Map.get(session, :calls_held_until) do
      until when is_integer(until) -> now < until
      _ -> false
    end
  end

  @doc """
  The client reported zone `zone_id` (after the server took or ignored it): when it is the zone the
  session has, the client is where the server put it, and the held calls go now. Returns the calls
  to send (`[{opcode, payload}]`, in the order they came) and the session.
  """
  @spec zone_reported(map(), non_neg_integer()) :: {[{atom(), binary()}], map()}
  def zone_reported(session, zone_id) do
    if Map.has_key?(session, :calls_held_until) and zone_id != 0 and session[:zone_id] == zone_id,
      do: release(session),
      else: {[], session}
  end

  @doc """
  The release timer fired: the held calls go when the hold has run out (a later teleport may have
  extended it: then `{:later, ms}`, to arm the timer again).
  """
  @spec timer(map(), integer()) :: {[{atom(), binary()}], map()} | {:later, non_neg_integer()}
  def timer(session, now \\ now()) do
    case Map.get(session, :calls_held_until) do
      until when is_integer(until) and until > now and is_map_key(session, :held_calls) ->
        {:later, until - now}

      _ ->
        release(session)
    end
  end

  @doc "Stop holding: the calls held, in order, and the session without the hold."
  @spec release(map()) :: {[{atom(), binary()}], map()}
  def release(session) do
    {Map.get(session, :held_calls, []), Map.drop(session, [:calls_held_until, :held_calls])}
  end

  defp now, do: System.monotonic_time(:millisecond)
end
