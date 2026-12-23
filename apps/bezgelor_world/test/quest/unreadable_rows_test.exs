defmodule BezgelorWorld.Quest.UnreadableRowsTest do
  @moduledoc """
  One stored quest this version cannot read does not keep its player out (`Quest.DbStore.read/1`):
  the quest is in the log without progress, the others as they were, and its row is never written
  over. A database that does not answer is another thing: the read fails.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.{Quests, Repo, WriteBehind}
  alias BezgelorWorld.Quest.{DbStore, QuestLog}

  @good 3479
  # A unit record of an unknown form ("Reporting for Duty", which a call offers), and progress
  # that is no map at all.
  @odd_unit 3480
  @no_map 3667
  @no_number 3481

  setup do
    {_account, character} = account_with_character()

    for quest <- [@good, @odd_unit, @no_map, @no_number],
        do: {:ok, _} = Quests.save_quest_state(character.id, quest, :accepted, [1], 2)

    write(
      character.id,
      @odd_unit,
      ~s({"objectives": [{"index": 0, "current": 1}], "used_units": [{"o": 1, "new": 1}]})
    )

    write(character.id, @no_map, ~s([1, 2]))

    write(
      character.id,
      @no_number,
      ~s({"objectives": [{"index": 0, "current": "x"}], "state_flags": 2})
    )

    {:ok, id: character.id}
  end

  defp write(id, quest, json),
    do:
      Repo.query!(
        "UPDATE quests SET progress = '#{json}' WHERE character_id = $1 AND quest_id = $2",
        [id, quest]
      )

  defp rows(id) do
    WriteBehind.flush(id)

    Repo.query!(
      "SELECT quest_id, state, progress, updated_at FROM quests WHERE character_id = $1",
      [id]
    ).rows
    |> Map.new(fn [quest | rest] -> {quest, rest} end)
  end

  test "the other quests are read, and the unreadable ones are held without progress", ctx do
    assert {:ok, quests} = DbStore.read(ctx.id)
    log = QuestLog.new(quests)

    assert %{state: 1, objectives: [1 | _]} = log.quests[@good]

    for quest <- [@odd_unit, @no_map, @no_number] do
      assert %{state: 1, objectives: objectives} = log.quests[quest]
      assert Enum.all?(objectives, &(&1 == 0))
      assert {:error, _} = QuestLog.push(log, quest, %{})
    end

    # Held, so the call for it changes nothing (without the quest it would be Mentioned).
    assert {:ok, ^log, []} = QuestLog.mention(log, @odd_unit)
    assert {:ok, _, [_ | _]} = QuestLog.mention(QuestLog.new(), @odd_unit)
  end

  test "an unreadable row is never written over, and the others are saved", ctx do
    before = rows(ctx.id)

    for quest <- [@good, @odd_unit, @no_map, @no_number],
        do:
          DbStore.save_quest(ctx.id, %{id: quest, state: 2, flags: 2, objectives: [1], reset: nil})

    now = rows(ctx.id)
    assert now[@odd_unit] == before[@odd_unit]
    assert now[@no_map] == before[@no_map]
    assert now[@no_number] == before[@no_number]
    assert ["complete" | _] = now[@good]
  end

  test "any other fault of a save is not taken for an unreadable row", ctx do
    faulty = Stream.map([1], fn _ -> raise ArgumentError, "another fault" end)
    # A turn-in's save, which raises for its transaction to roll back.
    Process.put(:quest_tx, true)

    assert_raise ArgumentError, "another fault", fn ->
      DbStore.save_quest(ctx.id, %{id: @good, state: 2, flags: 2, objectives: faulty, reset: nil})
    end
  after
    Process.delete(:quest_tx)
  end

  test "a database that does not answer fails the read", ctx do
    Repo.query!("ALTER TABLE quests RENAME TO quests_away")
    assert {:error, _} = DbStore.read(ctx.id)
    # A reader that saves nothing gets an empty list.
    assert DbStore.load(ctx.id) == []
    Repo.query!("ALTER TABLE quests_away RENAME TO quests")
    assert {:ok, [_, _, _, _]} = DbStore.read(ctx.id)
  end

  # A pool of one connection with the release's load shedding (the test configuration has none).
  test "a busy connection pool is told apart: that read is worth another try", ctx do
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

    holder =
      spawn_link(fn ->
        Repo.put_dynamic_repo(pool)
        # (Connected first: a query that waits for that may be dropped too.)
        Enum.find(1..20, fn _ -> match?({:ok, _}, Repo.query("SELECT 1")) end)
        Repo.checkout(fn -> receive_go(test) end, timeout: :infinity)
        send(test, :released)
      end)

    assert_receive {:writing, ^holder}, 5_000
    Repo.put_dynamic_repo(pool)
    assert {:error, :busy} = DbStore.read(ctx.id)

    send(holder, :go)
    assert_receive :released, 5_000
    # (Outside the test's transaction, so there are no rows to see.)
    assert {:ok, []} = DbStore.read(ctx.id)
  after
    Repo.put_dynamic_repo(Repo)
  end

  test "writes still queued fail the read: what it would return is old", ctx do
    previous = Application.get_env(:bezgelor_db, :write_behind, [])
    Application.put_env(:bezgelor_db, :write_behind, Keyword.put(previous, :flush_timeout, 50))
    on_exit(fn -> Application.put_env(:bezgelor_db, :write_behind, previous) end)

    test = self()
    WriteBehind.enqueue(ctx.id, :quests, fn -> receive_go(test) end, what: "a slow write")
    assert_receive {:writing, writer}
    assert {:error, _} = DbStore.read(ctx.id)
    send(writer, :go)
    WriteBehind.flush(ctx.id, [:quests], 5_000)
    assert {:ok, _} = DbStore.read(ctx.id)
  end

  defp receive_go(test) do
    send(test, {:writing, self()})

    receive do
      :go -> :ok
    end
  end
end
