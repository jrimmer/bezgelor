defmodule BezgelorWorld.Rewards.RotationClaims do
  @moduledoc """
  The reward rotation bonuses each character has received (`BezgelorWorld.Rewards.Rotations`),
  until their rotation turns over: one ETS row per character and content,
  `{{character_id, content_id}, ends_at_ms, locked}`, where `locked` is the
  ServerRewardRotationLocked entries the group finder shows as done.

  A bonus is paid once per rotation, so the rows must outlive a zone change and a relog,
  but not the rotation; nothing is persisted (a restart forgets the claims of the rotations
  under way, at most a day of them). Rows that have ended are swept every ten minutes.
  """
  use GenServer

  @table :bezgelor_rotation_claims
  @sweep_ms 600_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Has `character_id` received content `content_id`'s bonus of the rotation under way?"
  @spec claimed?(integer(), integer()) :: boolean()
  def claimed?(character_id, content_id) do
    case :ets.lookup(@table, {character_id, content_id}) do
      [{_, ends_at, _}] -> ends_at > now_ms()
      [] -> false
    end
  rescue
    ArgumentError -> false
  end

  @doc "Record the claim, with its locked entries, until `ends_at_ms` (wall clock)."
  @spec put(integer(), integer(), integer(), [map()]) :: :ok
  def put(character_id, content_id, ends_at_ms, locked) do
    :ets.insert(@table, {{character_id, content_id}, ends_at_ms, locked})
    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "The locked entries of `character_id`'s claims still under way."
  @spec locked(integer() | nil) :: [map()]
  def locked(character_id) when is_integer(character_id) do
    now = now_ms()

    for {{^character_id, _}, ends_at, locked} <- :ets.match_object(@table, {{character_id, :_}, :_, :_}),
        ends_at > now,
        entry <- locked,
        do: entry
  rescue
    ArgumentError -> []
  end

  def locked(_), do: []

  @doc "Forget a character's claims (tests)."
  @spec clear(integer()) :: :ok
  def clear(character_id) do
    :ets.match_delete(@table, {{character_id, :_}, :_, :_})
    :ok
  rescue
    ArgumentError -> :ok
  end

  defp now_ms, do: System.system_time(:millisecond)

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = now_ms()
    :ets.select_delete(@table, [{{:_, :"$1", :_}, [{:<, :"$1", now}], [true]}])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end
