defmodule BezgelorWorld.BugReport.LogBuffer do
  @moduledoc """
  A short memory of the server log for bug reports (docs/design/bug-reports.md).

  A `:logger` handler copies the lines a report could need into an ETS table, and a bug report
  asks for the 60 seconds before it was filed:

  * every line that carries a `character_id` (the feature tags `[Quest]`, `[Cast]`, ... set it
    for the player's own actions), at `info` and above;
  * every `warning` and above logged by the game server's own code (`BezgelorWorld`,
    `BezgelorProtocol`, `BezgelorCore`, `BezgelorData`), whoever it is about.

  Nothing is kept from the website, the login (STS) server, the API, Phoenix or Plug, not even
  a line that carries a `character_id`: their warnings are about accounts, not the game, and the
  portal's navigate warning once put a sign-in URL with an e-mail address and a token into a
  player's report (production report 21). Lines with no logging module (OTP crash reports) are
  not kept either.

  When a report is built, `lines/2` returns only the filing character's own lines and the
  warnings that carry no character (server-side problems), never another player's lines. Text
  is passed through `redact/1` (e-mail addresses and IP addresses out), lines tagged `[Chat]`
  or `[Moderation]` are never kept, and each line is cut to #{300} characters.

  Cost: one ETS insert per kept line, in the process that logged. The table keeps five minutes
  and at most #{4000} rows (a sweep every 5 seconds); debug lines are never copied. The handler
  never raises into the logging process.
  """
  use GenServer

  @table :bezgelor_bug_log_buffer
  @handler_id :bezgelor_bug_log_buffer
  @max_rows 4_000
  @keep_us 300_000_000
  @max_text 300
  @sweep_ms 5_000
  @drop_prefixes ["[Chat]", "[Moderation]"]
  @warning_levels [:warning, :error, :critical, :alert, :emergency]
  # Modules whose warnings a report keeps, and modules nothing is ever kept from.
  @game_prefixes [
    "Elixir.BezgelorWorld.",
    "Elixir.BezgelorProtocol.",
    "Elixir.BezgelorCore.",
    "Elixir.BezgelorData."
  ]
  @denied_prefixes [
    "Elixir.BezgelorPortal.",
    "Elixir.BezgelorPortalWeb.",
    "Elixir.BezgelorAuth.",
    "Elixir.BezgelorApi.",
    "Elixir.Phoenix.",
    "Elixir.Plug."
  ]

  # -- :logger handler callbacks ----------------------------------------------------------

  @doc false
  def log(%{level: level, msg: msg, meta: meta}, _config) do
    character_id = Map.get(meta, :character_id)

    if keep?(level, character_id, logging_module(meta)) do
      text = format(msg)

      unless Enum.any?(@drop_prefixes, &String.starts_with?(text, &1)) do
        key = {System.system_time(:microsecond), :erlang.unique_integer([:monotonic])}

        :ets.insert(
          @table,
          {key, level, redact(text), character_id, Map.get(meta, :zone_id),
           Map.get(meta, :instance_id)}
        )
      end
    end

    :ok
  rescue
    _ -> :ok
  catch
    _, _ -> :ok
  end

  def log(_event, _config), do: :ok

  @doc false
  # Which lines a report may keep: see the moduledoc.
  def keep?(:debug, _character_id, _module), do: false

  def keep?(level, character_id, module) do
    name = if is_atom(module) and module != nil, do: Atom.to_string(module), else: ""

    cond do
      Enum.any?(@denied_prefixes, &String.starts_with?(name, &1)) -> false
      is_integer(character_id) -> true
      level in @warning_levels -> Enum.any?(@game_prefixes, &String.starts_with?(name, &1))
      true -> false
    end
  end

  # Elixir's Logger puts `mfa: {module, function, arity}` in the metadata of every call.
  defp logging_module(%{mfa: {module, _function, _arity}}) when is_atom(module), do: module
  defp logging_module(%{module: module}) when is_atom(module), do: module
  defp logging_module(_meta), do: nil

  defp format({:string, chardata}), do: chardata |> IO.chardata_to_string() |> cut()
  defp format({:report, report}), do: report |> inspect(limit: 8) |> cut()

  defp format({format, args}) when is_list(args) or is_tuple(args),
    do: format |> :io_lib.format(args) |> IO.chardata_to_string() |> cut()

  defp format(other), do: other |> inspect(limit: 8) |> cut()

  defp cut(text), do: text |> String.replace(~r/\s+/u, " ") |> String.slice(0, @max_text)

  # -- reading ----------------------------------------------------------------------------

  @doc """
  The lines for a report: `[%{at: DateTime, level: atom, text: String.t()}]`, oldest first.

  Options: `:since_us` (system time in microseconds, default 60 s ago), `:zone` (`{world_id,
  instance_id}`, restricts the character-less warnings to that zone or to lines that name no
  zone), `:limit` (60).
  """
  @spec lines(integer() | nil, keyword()) :: [map()]
  def lines(character_id, opts \\ []) do
    now = System.system_time(:microsecond)
    since = Keyword.get(opts, :since_us, now - 60_000_000)
    zone = Keyword.get(opts, :zone)
    limit = Keyword.get(opts, :limit, 60)

    @table
    |> :ets.select([{{{:"$1", :_}, :_, :_, :_, :_, :_}, [{:>=, :"$1", since}], [:"$_"]}])
    |> Enum.filter(fn {_key, level, _text, cid, zone_id, instance_id} ->
      cond do
        cid != nil -> cid == character_id and level != :debug
        true -> same_zone?(zone, zone_id, instance_id)
      end
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.take(-limit)
    |> Enum.map(fn {{at, _}, level, text, _cid, _z, _i} ->
      %{at: DateTime.from_unix!(at, :microsecond), level: level, text: text}
    end)
  rescue
    ArgumentError -> []
  end

  defp same_zone?(nil, _zone_id, _instance_id), do: true
  defp same_zone?(_zone, nil, _instance_id), do: true

  defp same_zone?({world_id, instance_id}, zone_id, inst),
    do: zone_id == world_id and (inst == nil or inst == instance_id)

  @doc """
  E-mail addresses (also percent-encoded, as in a URL), IPv4 addresses and secrets out of a log line:
  the value of a token, e-mail, password, key or code query parameter, and any Phoenix token
  (they start with `SFMyNTY.`). The portal's navigate warning logs a whole `/auth/callback` URL.
  """
  @spec redact(String.t()) :: String.t()
  def redact(text) do
    text
    |> String.replace(
      ~r/([?&](?:token|email|password|passwd|secret|key|code|totp_verified)=)[^&\s"'<>]+/i,
      "\\1<redacted>"
    )
    |> String.replace(~r/\bSFMyNTY\.[A-Za-z0-9_\-.]+/, "<token>")
    |> String.replace(~r/[A-Za-z0-9._+\-]+%40[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/iu, "<email>")
    |> String.replace(~r/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/u, "<email>")
    |> String.replace(~r/\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b/, "<ip>")
  end

  @doc "How many rows the table holds (tests, metrics)."
  def size, do: :ets.info(@table, :size)

  @doc "Whether the handler is installed."
  def installed?, do: match?({:ok, _}, :logger.get_handler_config(@handler_id))

  # -- table owner and sweeper --------------------------------------------------------------

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :ordered_set, write_concurrency: true])

    case :logger.add_handler(@handler_id, __MODULE__, %{level: :info, config: %{}}) do
      :ok -> :ok
      {:error, {:already_exist, _}} -> :ok
    end

    Process.send_after(self(), :sweep, @sweep_ms)
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    sweep()
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, _state) do
    :logger.remove_handler(@handler_id)
    :ok
  end

  @doc false
  def sweep do
    cutoff = System.system_time(:microsecond) - @keep_us

    :ets.select_delete(@table, [
      {{{:"$1", :_}, :_, :_, :_, :_, :_}, [{:<, :"$1", cutoff}], [true]}
    ])

    excess = :ets.info(@table, :size) - @max_rows

    if excess > 0 do
      @table |> :ets.first() |> drop_oldest(excess)
    end

    :ok
  end

  defp drop_oldest(:"$end_of_table", _), do: :ok
  defp drop_oldest(_key, n) when n <= 0, do: :ok

  defp drop_oldest(key, n) do
    next = :ets.next(@table, key)
    :ets.delete(@table, key)
    drop_oldest(next, n - 1)
  end
end
