defmodule BezgelorWorld.Matching.Hooks do
  @moduledoc """
  Work the group finder does in a player's own connection process (sent by
  `Matching.Manager` as `{:run, from, ref, fun}`, serialised with the player's
  own messages; see `BezgelorProtocol.Connection`): teleporting into a
  match's instance and out of it. Both return `{result, packets, state}`.
  """

  alias BezgelorWorld.Instances

  require Logger

  @doc """
  Runs `fun` only while the connection plays character `cid`. The player may have logged out and
  entered the world with another character on the same connection since the Manager took it.
  """
  @spec for_character(map(), pos_integer(), (map() -> {term(), list(), map()})) :: {term(), list(), map()}
  def for_character(state, cid, fun) do
    if state.session_data[:character_id] == cid, do: fun.(state), else: {{:error, :not_in_world}, [], state}
  end

  @doc """
  Teleport the connection's player to the entrance of instance
  `{world_id, instance_id}` (NexusForever `MatchTeamMember.TeleportToMatch`).
  Already inside it: nothing to do. Refusals (dead, a teleport pending, on a
  taxi, not in the world) come back as `{:error, reason}` and are retried by
  the Manager.
  """
  @spec teleport_in(map(), {non_neg_integer(), non_neg_integer()}, 0 | 1 | nil) :: {:ok | {:error, atom()}, list(), map()}
  def teleport_in(state, {world_id, instance_id} = key, team \\ nil) do
    session = state.session_data

    if session[:zone_key] == key and not Map.get(session, :pending_teleport, false) do
      {:ok, [], state}
    else
      # `team`: a battleground has a start per team (0 Red, 1 Blue).
      location = %{world_id: world_id, position: :entrance, instance: %{instance_id: instance_id, team: team}}

      case BezgelorProtocol.Teleport.teleport_to(state, location) do
        {:ok, packets, state} ->
          Logger.info("[Matching] #{session[:character_name]} teleports into #{inspect(key)}")
          {:ok, packets, state}

        {:error, reason, packets, state} ->
          {{:error, reason}, packets, state}
      end
    end
  end

  @doc """
  Teleport the connection's player out of instance `key` to its return
  location, if it is in it (the instance may have been left already).
  """
  @spec exit_instance(map(), {non_neg_integer(), non_neg_integer()}, atom()) :: {:ok | {:error, atom()}, list(), map()}
  def exit_instance(state, key, reason) do
    if state.session_data[:zone_key] == key do
      case Instances.exit_instance(state, reason) do
        {:ok, packets, state} -> {:ok, packets, state}
        {{:error, why}, packets, state} -> {{:error, why}, packets, state}
      end
    else
      {{:error, :not_in_instance}, [], state}
    end
  end
end
