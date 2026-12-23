defmodule BezgelorWorld.E2E.QuestsUnreadableSessionTest do
  @moduledoc """
  A player whose stored quests cannot be read does not enter the world (`PlayerQuests.read/1`).
  Nobody is let in with an empty log for stored quests. The database fails here by the `quests` table going away for a moment, at each of the
  three reads of a login: the character select, the world entry, and the zone's own.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.EntityId
  alias BezgelorDb.{Quests, Repo, WriteBehind}
  alias BezgelorProtocol.{PacketWriter, TcpListener}
  alias BezgelorWorld.{GroupRun, TestClient}
  alias BezgelorWorld.Quest.DbStore
  alias BezgelorWorld.Zone.Instance

  @moduletag timeout: 180_000

  # "Reporting for Duty", which a call offers: taken, its first objective done.
  @quest 3480
  @zone {426, 1}
  # The Siege of Tempest Refuge.
  @instance 1233
  # ServerForceKick: "Lost connection with world server."
  @lost_world_server 15

  defmodule ZoneCannotRead do
    @moduledoc """
    The database store, whose reads fail in a zone's process only; with `{:busy, where, reads, pool}`
    the first read in the zone or in a connection (`where`) goes to `pool` and `reads` counts them.
    """
    @behaviour BezgelorWorld.Quest.Store

    alias BezgelorDb.Repo
    alias BezgelorWorld.Quest.DbStore

    @impl true
    def read(id) do
      case Application.get_env(:bezgelor_world, :zone_read_test) do
        {:busy, where, reads, pool} ->
          if(where == here(), do: count(id, reads, pool), else: DbStore.read(id))

        other ->
          read(id, zone?() and other)
      end
    end

    defp here, do: if(zone?(), do: :zone, else: :connection)

    defp count(id, reads, pool) do
      :counters.add(reads, 1, 1)
      if :counters.get(reads, 1) == 1, do: Repo.put_dynamic_repo(pool)
      DbStore.read(id)
    after
      Repo.put_dynamic_repo(Repo)
    end

    defp read(id, how) do
      case how do
        false ->
          DbStore.read(id)

        nil ->
          {:error, :unavailable}

        ms ->
          Process.sleep(ms)
          DbStore.read(id)
      end
    end

    @impl true
    def load(id), do: if(zone?(), do: [], else: DbStore.load(id))

    defp zone?, do: Registry.keys(BezgelorWorld.ZoneRegistry, self()) != []

    def transactional?, do: true
    @impl true
    defdelegate save_quest(id, quest), to: DbStore
    @impl true
    defdelegate delete_quest(id, quest_id), to: DbStore
    @impl true
    defdelegate complete_quest(id, quest), to: DbStore
    @impl true
    defdelegate save_experience(id, xp, level, rest), to: DbStore
    @impl true
    defdelegate add_currency(id, type, amount), to: DbStore
    @impl true
    defdelegate add_account_currency(account_id, currency_id, amount, details), to: DbStore
  end

  setup_all do
    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: BezgelorProtocol.Connection,
        handler_opts: [connection_type: :world],
        name: :e2e_quests_unreadable_listener
      )

    on_exit(fn -> TcpListener.stop(:e2e_quests_unreadable_listener) end)
    {:ok, port: TcpListener.get_port(:e2e_quests_unreadable_listener)}
  end

  setup do
    store(DbStore)
    player = GroupRun.player("Unread", 1, 1, 3)
    {:ok, _} = Quests.save_quest_state(player.character.id, @quest, :accepted, [1, 0], 2)
    {:ok, player: player, id: player.character.id}
  end

  defp store(module) do
    previous = Application.fetch_env!(:bezgelor_world, :quest_store)
    Application.put_env(:bezgelor_world, :quest_store, module)
    on_exit(fn -> Application.put_env(:bezgelor_world, :quest_store, previous) end)
  end

  defp break, do: Repo.query!("ALTER TABLE quests RENAME TO quests_away")
  defp mend, do: Repo.query!("ALTER TABLE quests_away RENAME TO quests")

  # Everything stored about the character that a login or a logout could write.
  defp stored(id) do
    WriteBehind.flush(id)

    for {table, column} <- [
          {"quests", "character_id"},
          {"quest_history", "character_id"},
          {"characters", "id"}
        ],
        into: %{} do
      %{columns: columns, rows: rows} =
        Repo.query!("SELECT * FROM #{table} WHERE #{column} = $1 ORDER BY id", [id])

      {table, for(row <- rows, do: columns |> Enum.zip(row) |> Map.new())}
    end
  end

  defp at_select(port, p) do
    port
    |> TestClient.connect()
    |> TestClient.oracle_sample(3, 25)
    |> TestClient.skip_oracle([:server_item_add])
    |> TestClient.hello_realm(p.account.id, p.session_key, p.email)
    |> TestClient.send_packet(:client_character_list, <<>>)
    |> TestClient.expect(:server_character_list)
    |> elem(0)
  end

  defp select(client, id),
    do:
      TestClient.send_packet(
        client,
        :client_character_select,
        PacketWriter.new() |> PacketWriter.write_uint64(id) |> PacketWriter.to_binary()
      )

  defp loading(client, id) do
    {client, _} = client |> select(id) |> TestClient.expect(:server_player_create, 60_000)
    client
  end

  defp entered_world(client),
    do: TestClient.send_packet(client, :client_entered_world, <<647::little-16>>)

  # `{:ok, client}` once in the world, or `:sent_out` when the server closes the connection instead.
  defp let_in(client) do
    {client, _} = TestClient.expect(client, :server_player_entered_world, 60_000)
    {:ok, client}
  rescue
    error in ExUnit.AssertionError ->
      assert error.message == "connection :closed"
      :sent_out
  end

  # (The leave before it waits for the zone, at most 10 s: `Zone.Instance`.)
  defp closed?(socket) do
    case :gen_tcp.recv(socket, 0, 11_000) do
      {:ok, _} -> closed?(socket)
      {:error, reason} -> reason == :closed
    end
  end

  defp zone_log(id) do
    [{pid, _}] = Registry.lookup(BezgelorWorld.ZoneRegistry, @zone)
    :sys.get_state(pid, 30_000).player_info[EntityId.player(id)].quests
  end

  # A ServerEntityDestroy for `guid` within 10 s.
  defp destroyed?(client, guid, tries \\ 50) do
    {client, inbox} = TestClient.collect(client, 200)

    Enum.any?(inbox, &match?({:server_entity_destroy, <<^guid::little-32, _::bits>>}, &1)) or
      (tries > 0 and destroyed?(client, guid, tries - 1))
  end

  # (A player refused before anyone entered leaves the zone unstarted.)
  defp in_zone?(id),
    do:
      Registry.lookup(BezgelorWorld.ZoneRegistry, @zone) != [] and
        Instance.get_entity(@zone, EntityId.player(id)) != :error

  # Logs in and has the quest as it was stored.
  defp plays(client, id) do
    {client, _} =
      client |> entered_world() |> TestClient.expect(:server_player_entered_world, 120_000)

    assert %{state: 1, objectives: [1 | _]} = zone_log(id).quests[@quest]
    client
  end

  test "at the character select: refused there, nothing written, and the same client may try again",
       ctx do
    client = at_select(ctx.port, ctx.player)
    before = stored(ctx.id)

    break()
    client = select(client, ctx.id)
    {client, _} = TestClient.expect(client, :server_character_select_fail)
    mend()

    refute Enum.any?(client.inbox, &match?({:server_player_create, _}, &1))
    assert stored(ctx.id) == before

    client |> TestClient.clear() |> loading(ctx.id) |> plays(ctx.id) |> TestClient.close()
  end

  test "at the world entry: sent out with a reason, nothing written, and a new login works",
       ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)
    before = stored(ctx.id)

    break()
    {client, reason} = client |> entered_world() |> TestClient.expect(:server_force_kick)
    mend()

    assert reason == <<@lost_world_server>>
    assert closed?(client.socket)
    refute in_zone?(ctx.id)
    assert stored(ctx.id) == before

    ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id) |> TestClient.close()
  end

  test "in the zone: the zone goes on without the player, who is sent out", ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)
    before = stored(ctx.id)

    store(ZoneCannotRead)
    {client, reason} = client |> entered_world() |> TestClient.expect(:server_force_kick)
    [{zone, _}] = Registry.lookup(BezgelorWorld.ZoneRegistry, @zone)

    assert reason == <<@lost_world_server>>
    assert closed?(client.socket)
    assert Process.alive?(zone)
    refute in_zone?(ctx.id)
    assert stored(ctx.id)["quests"] == before["quests"]

    Application.put_env(:bezgelor_world, :quest_store, DbStore)
    ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id) |> TestClient.close()
    assert [{^zone, _}] = Registry.lookup(BezgelorWorld.ZoneRegistry, @zone)
  end

  test "in the zone, for a player whose old connection is still there: the others lose sight of them",
       ctx do
    other = GroupRun.player("Watcher", 2, 4, 3)
    watcher = GroupRun.enter(ctx.port, other)
    old = ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id)
    {watcher, _} = TestClient.expect(watcher, :server_entity_create)
    watcher = TestClient.clear(watcher)
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)

    store(ZoneCannotRead)
    {_client, _} = client |> entered_world() |> TestClient.expect(:server_force_kick)

    guid = EntityId.player(ctx.id)
    assert destroyed?(watcher, guid)
    refute in_zone?(ctx.id)
    TestClient.close(old)
  end

  # The zone reads before it lets the old registration go, whose last saves may still be queued.
  test "entering again while a quest's save is still queued: the new log has it", ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id)
    guid = EntityId.player(ctx.id)
    [{zone, _}] = Registry.lookup(BezgelorWorld.ZoneRegistry, @zone)
    {:ok, entity} = Instance.get_entity(@zone, guid)
    %{character: character, connection: connection} = :sys.get_state(zone).player_info[guid]

    # The character's writer is held, so that the save is not done yet when the zone reads.
    test = self()

    WriteBehind.enqueue(ctx.id, :quests, fn ->
      send(test, {:writing, self()})

      receive do
        :go -> :ok
      end
    end)

    assert_receive {:writing, writer}, 5_000
    DbStore.save_quest(ctx.id, %{id: @quest, state: 1, flags: 2, objectives: [1, 1], reset: nil})
    entry = Task.async(fn -> Instance.enter(@zone, entity, character, connection) end)

    assert Task.yield(entry, 1_000) == nil,
           "the entry did not wait for the queued save"

    send(writer, :go)
    assert :ok = Task.await(entry, 15_000)
    assert %{state: 1, objectives: [1, 1 | _]} = zone_log(ctx.id).quests[@quest]
    TestClient.close(client)
  end

  # The zone answers an entry within 10 s or the call ends (`Zone.Instance`).
  test "a zone that waits for the quests longer than the entry waits for the zone", ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)
    before = stored(ctx.id)["quests"]

    store(ZoneCannotRead)
    Application.put_env(:bezgelor_world, :zone_read_test, 11_000)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :zone_read_test) end)
    {client, reason} = client |> entered_world() |> TestClient.expect(:server_force_kick)

    assert reason == <<@lost_world_server>>
    assert closed?(client.socket)
    GroupRun.until(fn -> not in_zone?(ctx.id) end, "the player to leave the zone")
    assert stored(ctx.id)["quests"] == before
  end

  # A pool with the release's load shedding whose only connection is taken: the read's query is dropped.
  defp busy_reads(where) do
    test = self()

    pool =
      start_supervised!(
        {Repo,
         name: nil,
         pool: DBConnection.ConnectionPool,
         pool_size: 1,
         queue_target: 50,
         queue_interval: 1_000}
      )

    spawn_link(fn ->
      Repo.put_dynamic_repo(pool)
      # (Connected first: a query that waits for that may be dropped too.)
      Enum.find(1..20, fn _ -> match?({:ok, _}, Repo.query("SELECT 1")) end)

      Repo.checkout(
        fn ->
          send(test, :taken)
          Process.sleep(:infinity)
        end,
        timeout: :infinity
      )
    end)

    assert_receive :taken, 5_000
    reads = :counters.new(1, [])
    store(ZoneCannotRead)
    Application.put_env(:bezgelor_world, :zone_read_test, {:busy, where, reads, pool})
    on_exit(fn -> Application.delete_env(:bezgelor_world, :zone_read_test) end)
    reads
  end

  test "no free database connection for a moment: the player is in, with their quests", ctx do
    client = at_select(ctx.port, ctx.player)
    reads = busy_reads(:connection)

    client = loading(client, ctx.id)
    assert :counters.get(reads, 1) == 2

    :counters.put(reads, 1, 0)
    client = plays(client, ctx.id)
    assert :counters.get(reads, 1) == 2
    TestClient.close(client)
  end

  test "no free database connection for the zone's own read: it reads once, and a new login works",
       ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)
    before = stored(ctx.id)["quests"]
    reads = busy_reads(:zone)

    {client, reason} = client |> entered_world() |> TestClient.expect(:server_force_kick)
    assert reason == <<@lost_world_server>>
    assert closed?(client.socket)
    assert :counters.get(reads, 1) == 1
    assert stored(ctx.id)["quests"] == before

    ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id) |> TestClient.close()
  end

  test "into an instance: sent out, and the next login has the quests", ctx do
    previous = Application.get_env(:bezgelor_world, :gm_commands_for_all)
    Application.put_env(:bezgelor_world, :gm_commands_for_all, true)

    on_exit(fn ->
      Application.put_env(:bezgelor_world, :gm_commands_for_all, previous)
      for i <- BezgelorWorld.Instances.list(), do: BezgelorWorld.Instances.force_reset(i.key)
    end)

    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id)
    before = stored(ctx.id)["quests"]
    client = client |> TestClient.clear() |> GroupRun.chat("!instance enter #{@instance}")
    {client, @instance} = GroupRun.change_world(client)
    {client, _} = TestClient.expect(client, :server_instance_settings)

    break()
    {client, reason} = client |> entered_world() |> TestClient.expect(:server_force_kick)
    mend()

    assert reason == <<@lost_world_server>>
    assert closed?(client.socket)
    assert stored(ctx.id)["quests"] == before
    ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id) |> TestClient.close()
  end

  test "a quest whose row cannot be read does not keep the player out", ctx do
    {:ok, _} = Quests.save_quest_state(ctx.id, 3481, :accepted, [1], 2)

    Repo.query!(
      ~s(UPDATE quests SET progress = '{"objectives": [{"index": 0, "current": "x"}]}' WHERE character_id = $1 AND quest_id = 3481),
      [ctx.id]
    )

    before = stored(ctx.id)["quests"]
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id) |> plays(ctx.id)
    assert %{state: 1, objectives: [0 | _]} = zone_log(ctx.id).quests[3481]
    TestClient.close(client)
    GroupRun.until(fn -> not in_zone?(ctx.id) end, "the logout")

    assert Enum.find(stored(ctx.id)["quests"], &(&1["quest_id"] == 3481)) ==
             Enum.find(before, &(&1["quest_id"] == 3481))
  end

  test "a call for a quest the player has does not write over it after a failed read", ctx do
    client = ctx.port |> at_select(ctx.player) |> loading(ctx.id)
    before = stored(ctx.id)["quests"]

    break()
    arrived = client |> entered_world() |> let_in()
    mend()

    # Let in, the client answers the call for the quest (ClientCommunicatorAction, engaged).
    with {:ok, client} <- arrived do
      action =
        PacketWriter.new()
        |> PacketWriter.write_bits(@quest, 15)
        |> PacketWriter.write_bits(1, 1)
        |> PacketWriter.to_binary()

      client
      |> TestClient.send_packet(:client_communicator_action, action)
      |> TestClient.expect(:server_quest_state_change)
    end

    assert stored(ctx.id)["quests"] == before
  end
end
