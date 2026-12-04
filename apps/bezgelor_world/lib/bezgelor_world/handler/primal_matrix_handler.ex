defmodule BezgelorWorld.Handler.PrimalMatrixHandler do
  @moduledoc """
  ClientPrimalMatrixSave: the player adds allocations to its Primal Matrix
  (`BezgelorWorld.PrimalMatrix` decides whether it may; `BezgelorDb.PrimalMatrix` takes the essences
  and records them together). The answer is always the whole matrix (ServerPrimalMatrix): the new
  one, or the unchanged one when the request is refused, which drops the client's pending changes.
  The zone instance learns the allocations (spell prerequisite 292), and an accepted save
  progresses quest objectives of type 48, "assign essence to the Primal Matrix's starting node"
  ("The Primal Matrix", 10604 and 10605: the starter is the first node any matrix takes).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.{ClientPrimalMatrixSave, ServerPrimalMatrix}
  alias BezgelorWorld.PrimalMatrix
  alias BezgelorWorld.Zone.Instance

  require Logger

  @assign_essence 48

  @impl true
  def handle(payload, state) do
    with %{id: character_id, account_id: account_id} = character <- state.session_data[:character],
         {:ok, adds} <- ClientPrimalMatrixSave.read(payload) do
      current = BezgelorDb.PrimalMatrix.nodes(character_id)

      {saved?, nodes} =
        with {:ok, adds, costs} <- PrimalMatrix.validate(current, adds),
             {:ok, nodes} <- BezgelorDb.PrimalMatrix.allocate(character_id, account_id, adds, costs) do
          Logger.info("[PrimalMatrix] #{character.name} added #{inspect(adds)} for #{inspect(costs)}")
          {true, nodes}
        else
          {:error, reason} ->
            Logger.info("[PrimalMatrix] #{character.name} refused #{inspect(adds)}: #{inspect(reason)}")
            {false, current}
        end

      with world_id when not is_nil(world_id) <- state.session_data[:world_id],
           guid when not is_nil(guid) <- state.session_data[:entity_guid],
           zone = {world_id, state.session_data[:instance_id] || 1} do
        Instance.set_primal_matrix(zone, guid, nodes)
        if saved?, do: Instance.quest_objective(zone, guid, @assign_essence, 0)
      end

      {:reply, :server_primal_matrix, packet(nodes, Map.get(character, :class)), state}
    else
      _ -> {:ok, state}
    end
  end

  @doc "ServerPrimalMatrix for allocations `nodes` of a character of `class`, encoded."
  @spec packet(map(), integer() | nil) :: binary()
  def packet(nodes, class) do
    message = %ServerPrimalMatrix{nodes: Enum.sort(nodes), amp_points: PrimalMatrix.amp_points(nodes, class)}
    {:ok, w} = ServerPrimalMatrix.write(message, PacketWriter.new())
    PacketWriter.to_binary(w)
  end
end
