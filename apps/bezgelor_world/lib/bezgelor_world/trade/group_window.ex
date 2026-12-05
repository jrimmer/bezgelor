defmodule BezgelorWorld.Trade.GroupWindow do
  @moduledoc """
  Bind-on-pickup items looted in a group stay tradable to the group members
  who were there for two hours (`Trade.Rules.tradable/2`). The client is told
  with ServerItemModified, which lets it offer the item to those characters
  until the window ends.

  One ETS row per item, `{item_guid, character_ids, ends_at_ms, holder_id}` in
  wall-clock milliseconds, swept every ten minutes of rows that have ended. Only
  the holder may give the item. The window closes when the item is traded or
  equipped, and is told to the client again at login (`packets/1`). Nothing is
  persisted: a server restart closes the windows.
  """
  use GenServer

  @table :bezgelor_trade_group_windows
  @window_ms 7_200_000
  @sweep_ms 600_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "How long a window stays open (ms)."
  def window_ms, do: @window_ms

  @doc "Open the window of `holder_id`'s item `item_guid` to `character_ids`."
  @spec open(integer(), integer(), [integer()]) :: :ok
  def open(item_guid, holder_id, character_ids) when is_integer(item_guid) and character_ids != [] do
    :ets.insert(@table, {item_guid, character_ids, now_ms() + @window_ms, holder_id})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def open(_item_guid, _holder_id, _character_ids), do: :ok

  @doc "May `holder_id` still trade item `item_guid` to `character_id`?"
  @spec allows?(integer(), integer() | nil, integer() | nil) :: boolean()
  def allows?(item_guid, holder_id, character_id) when is_integer(item_guid) and is_integer(character_id) do
    case :ets.lookup(@table, item_guid) do
      [{_, ids, ends_at, ^holder_id}] -> ends_at > now_ms() and character_id in ids
      _ -> false
    end
  rescue
    ArgumentError -> false
  end

  def allows?(_item_guid, _holder_id, _character_id), do: false

  @doc "The ServerItemModified of each window `holder_id` still has open, for its login."
  @spec packets(integer()) :: [struct()]
  def packets(holder_id) do
    now = now_ms()
    realm = BezgelorWorld.Social.realm_id()

    for {item_guid, ids, ends_at, ^holder_id} <- :ets.tab2list(@table), ends_at > now do
      %BezgelorProtocol.Packets.World.ServerItemModified{
        item_guid: item_guid,
        characters: Enum.map(ids, &{realm, &1}),
        ms: ends_at - now
      }
    end
  rescue
    ArgumentError -> []
  end

  @doc "Close the window of an item (it changed hands or was equipped)."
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
    :ets.select_delete(@table, [{{:_, :_, :"$1", :_}, [{:"=<", :"$1", now}], [true]}])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, state}
  end
end
