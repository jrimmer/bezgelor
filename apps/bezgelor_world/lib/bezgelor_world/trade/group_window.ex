defmodule BezgelorWorld.Trade.GroupWindow do
  @moduledoc """
  Bind-on-pickup items looted in a group stay tradable to the group members
  who were there for two hours (`Trade.Rules.tradable/2`). The client is told
  with ServerItemModified, which lets it offer the item to those characters
  until the window ends.

  One ETS row per item, `{item_guid, character_ids, ends_at_ms}` in wall-clock
  milliseconds, swept every ten minutes of rows that have ended. Nothing is
  persisted: a server restart closes the windows.
  """
  use GenServer

  @table :bezgelor_trade_group_windows
  @window_ms 7_200_000
  @sweep_ms 600_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "How long a window stays open (ms)."
  def window_ms, do: @window_ms

  @doc "Open the window of item `item_guid` to `character_ids`."
  @spec open(integer(), [integer()]) :: :ok
  def open(item_guid, character_ids) when is_integer(item_guid) and character_ids != [] do
    :ets.insert(@table, {item_guid, character_ids, now_ms() + @window_ms})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def open(_item_guid, _character_ids), do: :ok

  @doc "May item `item_guid` still be traded to `character_id`?"
  @spec allows?(integer(), integer() | nil) :: boolean()
  def allows?(item_guid, character_id) when is_integer(item_guid) and is_integer(character_id) do
    case :ets.lookup(@table, item_guid) do
      [{_, ids, ends_at}] -> ends_at > now_ms() and character_id in ids
      [] -> false
    end
  rescue
    ArgumentError -> false
  end

  def allows?(_item_guid, _character_id), do: false

  @doc "Close the window of an item (it changed hands)."
  @spec close(integer()) :: :ok
  def close(item_guid) do
    :ets.delete(@table, item_guid)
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
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, state}
  end
end
