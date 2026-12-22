defmodule BezgelorProtocol.CloseLog do
  @moduledoc """
  One log line about a client that leaves right after its instance was completed: the names and
  times of the last messages it was sent and sent us.

  A client that cannot use a message goes back to its login screen and tells the server nothing.
  The holders of a dungeon's own quest were cut this way within seconds of the last boss's death
  (GitHub #2408), and the server's records did not say after which message. The cause found since, a
  quest's Mentioned state after its Accepted, is fixed (`BezgelorProtocol.HeldCalls`). This line is the
  check on it: a client still cut there leaves a ServerQuestObjectiveUpdate near the end of the line if
  it is the same fault, and another message if it is not.

  A connection records only for a while. The zone tells the players of an instance when one of its
  bosses dies, before the kill's credit and loot are sent (`boss_killed/2`), and when its content is
  completed (`completed/2`; both from `BezgelorWorld.Zone.InstanceHooks`). Each lasts 15 seconds.
  If the client closes the connection within that time of the completion, `write/2` logs the line:

      [CloseLog] world 382: the client left (closed) 1204 ms after the instance's completion.
      Sent (ms from the completion): -2 ServerQuestStateChange; +0 ServerPublicEventEnd,
      ServerEntityCreate x2; +35 ServerEntityCommand x9 (to +880). Received: -40 ClientCastSpell

  `x2` is the same message twice in a row, `(to +880)` when the last of a row was sent. Message
  names and times only: no contents, and the line leaves out the process's log metadata, which
  names the account and the character.

  At any other time the cost is one match on the connection's `close_log` field for each message.
  The records are in the process dictionary, as `BezgelorProtocol.PacketStats`' count is, because
  not every caller of the send path keeps the state it returns.
  """

  alias BezgelorProtocol.Opcode

  require Logger

  @window_ms 15_000
  # Rows of equal messages kept, the newest; the line stays under the logger's 8 KiB.
  @sent_kept 60
  @received_kept 20

  @sent :close_log_sent
  @received :close_log_received

  @typedoc "Rows of equal messages, newest first (opcode, first and last time, count), and how many rows."
  @type rows :: {non_neg_integer(), [{atom() | integer(), integer(), integer(), pos_integer()}]}

  @doc "How long a boss's death and the completion are recorded for, in milliseconds."
  @spec window_ms() :: pos_integer()
  def window_ms, do: @window_ms

  # -- from the zone ------------------------------------------------------------------

  @doc "An instance's boss died: `connection` starts recording, before the kill's messages reach it."
  @spec boss_killed(pid(), non_neg_integer()) :: :ok
  def boss_killed(connection, world_id), do: tell(connection, {:boss_killed, world_id})

  @doc "The instance was completed: a client that leaves within `window_ms/0` from now is logged."
  @spec completed(pid(), non_neg_integer()) :: :ok
  def completed(connection, world_id), do: tell(connection, {:completed, world_id})

  defp tell(connection, event) do
    send(connection, {:close_log, event})
    :ok
  end

  # -- in the connection process ------------------------------------------------------

  @doc "The connection got `{:close_log, event}`; returns its new state."
  @spec handle(map(), term()) :: map()
  # A bot's connection has no client that could leave.
  def handle(%{client: client} = state, _event) when is_pid(client), do: state

  # The completion's own 15 seconds are running.
  def handle(%{close_log: %{completed_at: at}} = state, {:boss_killed, _world_id})
      when is_integer(at),
      do: state

  def handle(state, {:boss_killed, world_id}), do: record(state, world_id, nil)
  def handle(state, {:completed, world_id}), do: record(state, world_id, now())

  def handle(%{close_log: %{ref: ref}} = state, {:over, ref}) do
    Process.delete(@sent)
    Process.delete(@received)
    %{state | close_log: nil}
  end

  # The end of a recording that a later event has prolonged, or an event we do not know.
  def handle(state, _event), do: state

  defp record(state, world_id, completed_at) do
    ref = make_ref()
    Process.send_after(self(), {:close_log, {:over, ref}}, @window_ms)
    %{state | close_log: %{ref: ref, world_id: world_id, completed_at: completed_at}}
  end

  @doc "A message was sent to the client."
  @spec sent(map(), atom() | integer()) :: :ok
  def sent(%{close_log: %{}}, opcode), do: note(@sent, opcode, @sent_kept)
  def sent(_state, _opcode), do: :ok

  @doc "A message came from the client."
  @spec received(map(), atom() | integer()) :: :ok
  def received(%{close_log: %{}}, opcode), do: note(@received, opcode, @received_kept)
  def received(_state, _opcode), do: :ok

  @doc "The connection ends for `reason`: log the line if the client left soon after its instance's completion."
  @spec write(map(), atom()) :: :ok
  def write(%{close_log: %{completed_at: at, world_id: world_id}}, reason)
      when is_integer(at) and reason in [:closed, :tcp_error] do
    sent = Process.get(@sent, {0, []})
    received = Process.get(@received, {0, []})
    no_metadata = for {key, _value} <- Logger.metadata(), do: {key, nil}
    Logger.info(line(world_id, reason, now() - at, at, sent, received), no_metadata)
  rescue
    # The connection's end goes on to save the character: a line is not worth that.
    error -> Logger.warning("[CloseLog] no line: #{inspect(error.__struct__)}")
  end

  def write(_state, _reason), do: :ok

  defp note(key, opcode, kept) do
    Process.put(key, add(Process.get(key, {0, []}), opcode, now(), kept))
    :ok
  end

  # -- pure ---------------------------------------------------------------------------

  @doc "Add a message to `rows`, which keep at least the newest `kept` and at most twice as many."
  @spec add(rows(), atom() | integer(), integer(), pos_integer()) :: rows()
  def add({count, [{opcode, first, _last, times} | rest]}, opcode, now, _kept),
    do: {count, [{opcode, first, now, times + 1} | rest]}

  def add({count, rows}, opcode, now, kept) when count >= 2 * kept,
    do: {kept, [{opcode, now, now, 1} | Enum.take(rows, kept - 1)]}

  def add({count, rows}, opcode, now, _kept), do: {count + 1, [{opcode, now, now, 1} | rows]}

  @doc "The log line; times are milliseconds from the completion `at`."
  @spec line(non_neg_integer(), atom(), integer(), integer(), rows(), rows()) :: String.t()
  def line(world_id, reason, after_ms, at, sent, received) do
    "[CloseLog] world #{world_id}: the client left (#{reason}) #{after_ms} ms after the instance's completion. " <>
      "Sent (ms from the completion): #{names(sent, @sent_kept, at)}. " <>
      "Received: #{names(received, @received_kept, at)}"
  end

  defp names({_count, []}, _kept, _at), do: "nothing"

  defp names({_count, rows}, kept, at) do
    rows
    |> Enum.take(kept)
    |> Enum.reverse()
    |> Enum.chunk_by(fn {_opcode, first, _last, _times} -> first end)
    |> Enum.map_join("; ", fn [{_opcode, first, _last, _times} | _] = same_time ->
      "#{signed(first - at)} #{Enum.map_join(same_time, ", ", &name(&1, at))}"
    end)
  end

  defp name({opcode, _first, _last, 1}, _at), do: Opcode.name(opcode)
  defp name({opcode, same, same, times}, _at), do: "#{Opcode.name(opcode)} x#{times}"

  defp name({opcode, _first, last, times}, at),
    do: "#{Opcode.name(opcode)} x#{times} (to #{signed(last - at)})"

  defp signed(ms) when ms < 0, do: "#{ms}"
  defp signed(ms), do: "+#{ms}"

  defp now, do: System.monotonic_time(:millisecond)
end
