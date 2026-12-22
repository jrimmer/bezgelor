defmodule BezgelorProtocol.CloseLogTest do
  @moduledoc """
  GitHub #2408: a client that leaves within 15 seconds of its instance's completion leaves one
  log line with the names and times of the last messages, and nothing else of them. A connection
  records only from a boss's death or a completion, and stops by itself.
  """
  use ExUnit.Case
  @moduletag :no_client_data
  @moduletag :capture_log

  import ExUnit.CaptureLog

  alias BezgelorCrypto.PacketCrypt
  alias BezgelorProtocol.{CloseLog, Connection, Framing, Opcode, PacketRegistry, TcpListener}

  # A client opcode no protocol handler uses, and one nothing handles.
  @test_opcode :client_housing_residence_privacy_level
  @unhandled :server_hello
  @character "Somebody Here"

  defmodule WhoAmI do
    @behaviour BezgelorProtocol.Handler

    # As character selection does: the character's name is in the process's log metadata.
    @impl true
    def handle(_payload, state) do
      Logger.metadata(char: "Somebody Here")
      send(:persistent_term.get(BezgelorProtocol.CloseLogTest), {:connection, self()})
      {:ok, state}
    end
  end

  describe "the rows" do
    test "equal messages in a row are one row with its first and last time" do
      rows = Enum.reduce([{:a, 1}, {:a, 5}, {:b, 5}, {:a, 9}], {0, []}, &add(&1, &2, 10))
      assert rows == {3, [{:a, 9, 9, 1}, {:b, 5, 5, 1}, {:a, 1, 5, 2}]}
    end

    test "the newest are kept, and never more than twice as many as asked for" do
      rows =
        Enum.reduce(1..1_000, {0, []}, fn n, rows ->
          {count, list} = rows = add({n, n}, rows, 10)
          assert count == length(list)
          assert count <= 20
          rows
        end)

      {_count, list} = rows
      assert list |> Enum.take(10) |> Enum.map(&elem(&1, 0)) == Enum.to_list(1000..991//-1)
    end
  end

  test "the line names the messages in order, with their times from the completion" do
    sent =
      Enum.reduce(
        [
          {:server_quest_state_change, 98},
          {:server_public_event_end, 100},
          {:server_entity_create, 100},
          {:server_entity_create, 100},
          {:server_entity_command, 135},
          {:server_entity_command, 980}
        ],
        {0, []},
        &add(&1, &2, 100)
      )

    assert CloseLog.line(382, :closed, 1204, 100, sent, {0, []}) ==
             "[CloseLog] world 382: the client left (closed) 1204 ms after the instance's completion. " <>
               "Sent (ms from the completion): -2 #{Opcode.name(:server_quest_state_change)}; " <>
               "+0 ServerPublicEventEnd, ServerEntityCreate x2; " <>
               "+35 ServerEntityCommand x2 (to +880). Received: nothing"
  end

  test "a full line of the longest names stays under the logger's 8 KiB" do
    longest = Opcode.all() |> Enum.sort_by(&(-byte_size(Opcode.name(&1)))) |> Enum.take(2)

    rows = fn kept ->
      Enum.reduce(1..(3 * kept), {0, []}, fn n, rows ->
        opcode = Enum.at(longest, rem(n, 2))
        rows |> CloseLog.add(opcode, 10 * n, kept) |> CloseLog.add(opcode, 10 * n + 5, kept)
      end)
    end

    assert byte_size(CloseLog.line(3173, :tcp_error, 14_999, 0, rows.(80), rows.(20))) < 8_192
  end

  test "a connection that is not recording keeps nothing, and a bot's never records" do
    CloseLog.sent(%{close_log: nil}, :server_chat)
    CloseLog.received(%{connection_type: :world}, :client_chat)
    assert Process.get(:close_log_sent) == nil
    assert Process.get(:close_log_received) == nil

    bot = %{client: self(), close_log: nil}
    assert CloseLog.handle(bot, {:boss_killed, 382}) == bot
    assert CloseLog.handle(bot, {:completed, 382}) == bot
  end

  describe "a client's connection" do
    setup :connect

    test "that ends after the completion logs the last messages by name, once", ctx do
      CloseLog.boss_killed(ctx.pid, 382)
      Connection.send_packet(ctx.pid, :server_quest_state_change, "secret")
      CloseLog.completed(ctx.pid, 382)
      Connection.send_packet(ctx.pid, :server_chat, "secret")
      Connection.send_packet(ctx.pid, :server_chat, "secret")
      assert {[_, _, _], _} = recv_world(ctx.socket, ctx.crypt, ctx.buffer, 3)

      # Inside its wrapper, plain, and with no handler: each is named once.
      send_encrypted(ctx.socket, ctx.crypt, @test_opcode)
      assert_receive {:connection, _}, 5_000
      send_encrypted(ctx.socket, ctx.crypt, @unhandled)

      # The metadata the line must leave out is there.
      metadata = dictionary(ctx.pid)[:"$logger_metadata$"]
      assert %{conn_id: conn_id} = metadata

      assert [line] = lines_of(ctx, fn -> :gen_tcp.close(ctx.socket) end)

      assert line =~ ~r/world 382: the client left \(\w+\) \d+ ms after the instance's completion/
      assert [_, sent, received] = Regex.run(~r/Sent \(.*?\): (.*)\. Received: (.*)$/, line)
      assert sent =~ ~r/#{Opcode.name(:server_quest_state_change)}.*ServerChat x2/
      assert received =~ ~r/#{Opcode.name(@test_opcode)}.*#{Opcode.name(@unhandled)}/
      refute received =~ "ClientEncrypted"

      # No contents, no name, no address.
      refute line =~ "secret"
      refute line =~ @character
      refute line =~ to_string(conn_id)
      refute line =~ "127.0.0.1"
    end

    test "that ends after a boss's death but no completion logs nothing", ctx do
      CloseLog.boss_killed(ctx.pid, 382)
      Connection.send_packet(ctx.pid, :server_chat, <<1>>)
      assert lines_of(ctx, fn -> :gen_tcp.close(ctx.socket) end) == []
    end

    test "that ends at any other time logs nothing", ctx do
      Connection.send_packet(ctx.pid, :server_chat, <<1>>)
      assert lines_of(ctx, fn -> :gen_tcp.close(ctx.socket) end) == []
    end

    test "that the server ends logs nothing", ctx do
      CloseLog.completed(ctx.pid, 382)
      assert lines_of(ctx, fn -> send(ctx.pid, {:disconnect, "Kicked"}) end) == []
    end

    test "stops recording when the time is over, the completion's own time", ctx do
      CloseLog.boss_killed(ctx.pid, 382)
      %{ref: first, completed_at: nil} = :sys.get_state(ctx.pid).close_log
      CloseLog.completed(ctx.pid, 382)

      # The boss's 15 seconds end inside the completion's.
      send(ctx.pid, {:close_log, {:over, first}})
      # A later boss does not take the completion back.
      CloseLog.boss_killed(ctx.pid, 382)
      assert %{ref: ref, completed_at: at} = :sys.get_state(ctx.pid).close_log
      assert is_integer(at)

      Connection.send_packet(ctx.pid, :server_chat, <<1>>)
      _ = :sys.get_state(ctx.pid)
      assert {:close_log_sent, {1, [_]}} = List.keyfind(dictionary(ctx.pid), :close_log_sent, 0)

      send(ctx.pid, {:close_log, {:over, ref}})
      assert :sys.get_state(ctx.pid).close_log == nil
      refute List.keymember?(dictionary(ctx.pid), :close_log_sent, 0)
      assert lines_of(ctx, fn -> :gen_tcp.close(ctx.socket) end) == []
    end
  end

  defp add({opcode, at}, rows, kept), do: CloseLog.add(rows, opcode, at, kept)

  defp dictionary(pid), do: pid |> Process.info(:dictionary) |> elem(1)

  # The CloseLog lines logged from `fun` to the end of the connection.
  defp lines_of(ctx, fun) do
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)
    monitor = Process.monitor(ctx.pid)

    log =
      capture_log([level: :info, metadata: [:char, :conn_id]], fn ->
        fun.()
        assert_receive {:DOWN, ^monitor, :process, _, _}, 5_000
      end)

    log |> String.split("\n") |> Enum.filter(&(&1 =~ "[CloseLog]"))
  end

  defp connect(_context) do
    :persistent_term.put(__MODULE__, self())

    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: Connection,
        name: :test_close_log_listener,
        handler_opts: [connection_type: :world]
      )

    :ok = PacketRegistry.register(@test_opcode, WhoAmI)

    on_exit(fn ->
      PacketRegistry.unregister(@test_opcode)
      TcpListener.stop(:test_close_log_listener)
    end)

    port = TcpListener.get_port(:test_close_log_listener)
    {:ok, socket} = :gen_tcp.connect(~c"localhost", port, [:binary, active: false])
    crypt = PacketCrypt.new(PacketCrypt.key_from_auth_build())
    {[{:server_hello, _}], buffer} = recv_world(socket, crypt, <<>>, 1)

    :ok = :gen_tcp.send(socket, Framing.frame_packet(Opcode.to_integer(@test_opcode), <<>>))
    assert_receive {:connection, pid}, 5_000
    %{socket: socket, crypt: crypt, buffer: buffer, pid: pid}
  end

  defp send_encrypted(socket, crypt, opcode) do
    {:ok, encrypted} = PacketCrypt.encrypt(crypt, <<Opcode.to_integer(opcode)::little-16>>)
    payload = <<byte_size(encrypted) + 4::little-32, encrypted::binary>>
    frame = Framing.frame_packet(Opcode.to_integer(:client_encrypted), payload)
    :ok = :gen_tcp.send(socket, frame)
  end

  # Receive `count` server messages from inside ServerRealmEncrypted.
  defp recv_world(socket, crypt, buffer, count, acc \\ [])

  defp recv_world(_socket, _crypt, buffer, count, acc) when length(acc) >= count,
    do: {Enum.reverse(acc), buffer}

  defp recv_world(socket, crypt, buffer, count, acc) do
    {:ok, data} = :gen_tcp.recv(socket, 0, 5_000)
    {:ok, frames, rest} = Framing.parse_packets(buffer <> data)

    acc =
      Enum.reduce(frames, acc, fn {_opcode, <<_size::little-32, encrypted::binary>>}, acc ->
        {:ok, <<inner::little-16, payload::binary>>} = PacketCrypt.decrypt(crypt, encrypted)
        {:ok, name} = Opcode.from_integer(inner)
        [{name, payload} | acc]
      end)

    recv_world(socket, crypt, rest, count, acc)
  end
end
