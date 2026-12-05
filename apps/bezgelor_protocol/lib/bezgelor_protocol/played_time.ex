defmodule BezgelorProtocol.PlayedTime do
  @moduledoc """
  A character's time played (`/played`). The totals are kept with the character
  (`time_played_total`, `time_played_level`, in seconds). The connection holds
  `session_data[:played_counted_at]`, the monotonic second up to which its time is
  in the totals: the elapsed time is added every `@interval_ms`, at logout and
  when the connection ends (also on a loading screen), so a lost server loses at
  most that interval. A new level starts the level's counter again in the same
  update that stores the level (`BezgelorDb.Characters.set_experience/4`).
  """

  alias BezgelorDb.Characters

  @interval_ms 300_000

  @doc "Start counting at world entry. A session already counting is left as it is."
  @spec start(map()) :: map()
  def start(%{played_counted_at: at} = session) when is_integer(at), do: session

  def start(session) do
    token = make_ref()
    Process.send_after(self(), {:save_played, token}, @interval_ms)
    Map.merge(session, %{played_counted_at: now(), played_token: token})
  end

  @doc "The periodic save; a token of an earlier session ends its chain."
  @spec tick(map(), reference()) :: map()
  def tick(%{played_token: token} = session, token) do
    Process.send_after(self(), {:save_played, token}, @interval_ms)
    save(session)
  end

  def tick(session, _token), do: session

  @doc "Add the time not yet counted to the character's totals."
  @spec save(map()) :: map()
  def save(%{played_counted_at: at, character: %{id: id}} = session) when is_integer(at) do
    now = now()
    Characters.add_played(id, now - at)
    %{session | played_counted_at: now}
  end

  def save(session), do: session

  @doc "The character left the world: save and stop counting."
  @spec stop(map()) :: map()
  def stop(session), do: session |> save() |> Map.drop([:played_counted_at, :played_token])

  @doc "Seconds played and not yet in the totals."
  @spec pending(map()) :: non_neg_integer()
  def pending(%{played_counted_at: at}) when is_integer(at), do: max(now() - at, 0)
  def pending(_session), do: 0

  @doc "Seconds since the character entered the world."
  @spec session_seconds(map()) :: non_neg_integer()
  def session_seconds(%{world_entered_at: at}) when is_integer(at), do: max(now() - at, 0)
  def session_seconds(_session), do: 0

  defp now, do: System.monotonic_time(:second)
end
