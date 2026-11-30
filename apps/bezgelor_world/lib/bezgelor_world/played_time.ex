defmodule BezgelorWorld.PlayedTime do
  @moduledoc """
  A character's time played (`/played`): the totals kept with the character
  (`time_played_total`, `time_played_level`, in seconds) plus the time of the
  session not yet added to them.

  One ETS row per character in the world, `{character_id, login_at, since,
  level}` in monotonic seconds: `since` is when the totals were last brought up
  to date. The session's time is added to the totals when the character leaves
  the world (`stop/1`) and when it reaches a new level (`level/2`), which also
  starts the level's counter again.
  """
  use GenServer

  alias BezgelorDb.Characters

  @table :bezgelor_played_time

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "A character entered the world at `level`."
  @spec start(integer(), integer()) :: :ok
  def start(character_id, level) when is_integer(character_id) do
    now = now()
    :ets.insert(@table, {character_id, now, now, level})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def start(_character_id, _level), do: :ok

  @doc "The character is at `level`: a new level adds the session's time and starts the level's counter."
  @spec level(integer(), integer()) :: :ok
  def level(character_id, level) when is_integer(character_id) and is_integer(level) do
    case :ets.lookup(@table, character_id) do
      [{_, login_at, since, old}] when old != level ->
        Characters.add_played(character_id, now() - since)
        Characters.reset_level_played(character_id)
        :ets.insert(@table, {character_id, login_at, now(), level})
        :ok

      _ ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  def level(_character_id, _level), do: :ok

  @doc "The character left the world: the session's time goes to its totals."
  @spec stop(integer()) :: :ok
  def stop(character_id) when is_integer(character_id) do
    case :ets.lookup(@table, character_id) do
      [{_, _login_at, since, _level}] ->
        Characters.add_played(character_id, now() - since)
        :ets.delete(@table, character_id)
        :ok

      [] ->
        :ok
    end
  rescue
    ArgumentError -> :ok
  end

  def stop(_character_id), do: :ok

  @doc "`{session, pending}`: seconds since the character entered the world, and not yet in its totals."
  @spec session(integer()) :: {non_neg_integer(), non_neg_integer()}
  def session(character_id) do
    case :ets.lookup(@table, character_id) do
      [{_, login_at, since, _level}] -> {now() - login_at, now() - since}
      [] -> {0, 0}
    end
  rescue
    ArgumentError -> {0, 0}
  end

  defp now, do: System.monotonic_time(:second)

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, %{}}
  end
end
