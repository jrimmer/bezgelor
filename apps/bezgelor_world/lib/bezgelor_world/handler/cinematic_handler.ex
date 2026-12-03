defmodule BezgelorWorld.Handler.CinematicHandler do
  @moduledoc """
  ClientCinematicState (0x0720): the client's cinematic moved to a new state
  (NF `ClientCinematicStateHandler` -> `CinematicManager.HandleClientCinematicState`).
  The zone keeps the player's cinematic queue (`BezgelorWorld.Zone.ScriptHooks`):
  on Ended (3) the next queued cinematic plays. NF's Initialising / Finishing
  cases are TODOs there too (a "cinematic player state" spell, 49887, would make
  the player untargetable meanwhile).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.Packets.World.ClientCinematicState
  alias BezgelorWorld.Zone.Instance

  require Logger

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, %ClientCinematicState{state: cinematic_state}, _} <-
           ClientCinematicState.read(PacketReader.new(payload)),
         guid when is_integer(guid) <- session[:entity_guid],
         world_id when is_integer(world_id) <- session[:world_id] do
      Instance.cinematic_state({world_id, session[:instance_id] || 1}, guid, cinematic_state)

      # Ended (3): the view follows the player again, no longer the cinematic's camera.
      if cinematic_state == 3,
        do: {:ok, %{state | session_data: Map.delete(session, :camera_subject)}},
        else: {:ok, state}
    else
      {:error, reason} ->
        Logger.warning("[Script] Could not parse ClientCinematicState: #{inspect(reason)}")

      _ ->
        Logger.debug("[Script] ClientCinematicState while not in the world")
    end
    |> case do
      {:ok, state} -> {:ok, state}
      _ -> {:ok, state}
    end
  end
end
