defmodule BezgelorProtocol.Handler.DashHandler do
  @moduledoc """
  Handles ClientDash (0x00DE): the player double-tapped a direction.

  Layout: DashDirection, 3 bits (1 forward, 2 back, 3 left, 4 right;
  NexusForever `ClientDash`; the client's size function adds 3 bits,
  WildStar64.exe 0x14007ede0). The client has already checked the dash spell
  against its Dash resource and started moving; the zone casts the spell,
  which spends the charge (`BezgelorWorld.Zone.Mobility`).
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.Zone.Instance]}

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  require Logger

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, direction} <- read(payload),
         world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      # The zone decides (dead, mounted, direction, and the cast itself); an accepted dash
      # comes back as {:dash_granted}, and only then does the movement check allow its distance.
      ZoneInstance.mobility({world_id, session[:instance_id] || 1}, guid, {:dash, direction})
      {:ok, state}
    else
      {:error, reason} ->
        Logger.warning("[Mobility] Failed to parse ClientDash: #{inspect(reason)}")
        {:ok, state}

      _ ->
        {:ok, state}
    end
  end

  @doc "Parse ClientDash: the direction."
  @spec read(binary()) :: {:ok, non_neg_integer()} | {:error, term()}
  def read(payload) do
    with {:ok, direction, _reader} <- PacketReader.read_bits(PacketReader.new(payload), 3),
         do: {:ok, direction}
  end
end
