defmodule BezgelorWorld.Quest.RefusedEntryScriptsTest.Listener do
  @moduledoc "Keeps what the zone's scripts are told when a player goes."
  use BezgelorWorld.Script

  @impl true
  def on_load(_ctx), do: {[], []}

  @impl true
  def on_remove_from_map(%{type: :player} = player, ctx),
    do: {[], state(ctx) ++ [Map.take(player, [:same_instance?, :logout?])]}

  def on_remove_from_map(_entity, _ctx), do: :ok
end

defmodule BezgelorWorld.Quest.RefusedEntryScriptsTest.Store do
  @moduledoc "The memory store, whose read fails for the character named in `:unreadable_test`."
  @behaviour BezgelorWorld.Quest.Store

  alias BezgelorWorld.Quest.MemoryStore

  @impl true
  def read(id) do
    if Application.get_env(:bezgelor_world, :unreadable_test) == id,
      do: {:error, :unavailable},
      else: MemoryStore.read(id)
  end

  @impl true
  defdelegate load(id), to: MemoryStore
  @impl true
  defdelegate save_quest(id, quest), to: MemoryStore
  @impl true
  defdelegate delete_quest(id, quest_id), to: MemoryStore
  @impl true
  defdelegate complete_quest(id, quest), to: MemoryStore
  @impl true
  defdelegate save_experience(id, xp, level, rest), to: MemoryStore
  @impl true
  defdelegate add_currency(id, type, amount), to: MemoryStore
  @impl true
  defdelegate add_account_currency(account_id, currency_id, amount, details), to: MemoryStore
end

defmodule BezgelorWorld.Quest.RefusedEntryScriptsTest do
  @moduledoc """
  A player still registered in a zone who enters it again, and whose quests cannot be read, does not
  come back (`Zone.Instance`, `:enter`). The zone's scripts are told of a logout then, not of a
  reload: a script that waits for a reloading player (the SuperMall's run) would wait for nobody.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.RefusedEntryScriptsTest.{Listener, Store}

  setup do
    previous = Application.fetch_env!(:bezgelor_world, :quest_store)
    Application.put_env(:bezgelor_world, :quest_store, Store)

    on_exit(fn ->
      Application.put_env(:bezgelor_world, :quest_store, previous)
      Application.delete_env(:bezgelor_world, :unreadable_test)
    end)

    zone = start_zone(scripts: [{:map, :all, Listener, nil}])
    guid = enter(zone, connection())
    {:ok, entity} = Instance.get_entity(zone, guid)
    %{character: character} = info(zone, guid)
    {:ok, zone: zone, guid: guid, entity: entity, character: character}
  end

  defp info(zone, guid) do
    [{pid, _}] = Registry.lookup(BezgelorWorld.ZoneRegistry, zone)
    :sys.get_state(pid).player_info[guid]
  end

  defp told(zone), do: script_state(zone, "Listener")

  test "a re-entry that is refused is a logout for the scripts", ctx do
    Application.put_env(:bezgelor_world, :unreadable_test, ctx.character.id)

    assert {:error, :quests_unreadable} =
             Instance.enter(ctx.zone, ctx.entity, ctx.character, connection())

    assert told(ctx.zone) == [%{same_instance?: false, logout?: true}]
    assert info(ctx.zone, ctx.guid) == nil
    assert Instance.get_entity(ctx.zone, ctx.guid) == :error

    # And the next one is an entry like any other.
    Application.delete_env(:bezgelor_world, :unreadable_test)
    assert :ok = Instance.enter(ctx.zone, ctx.entity, ctx.character, connection())
    assert %{quests: %{}} = info(ctx.zone, ctx.guid)
  end

  test "a re-entry that is refused ends god mode, as a logout does", ctx do
    on_exit(fn -> BezgelorWorld.GodMode.set(ctx.guid, false) end)
    BezgelorWorld.GodMode.set(ctx.guid, true)
    Application.put_env(:bezgelor_world, :unreadable_test, ctx.character.id)

    assert {:error, :quests_unreadable} =
             Instance.enter(ctx.zone, ctx.entity, ctx.character, connection())

    refute BezgelorWorld.GodMode.on?(ctx.guid)
  end

  test "a re-entry that works is a reload for the scripts", ctx do
    assert :ok = Instance.enter(ctx.zone, ctx.entity, ctx.character, connection())
    assert told(ctx.zone) == [%{same_instance?: true, logout?: false}]
  end

  test "a first entry that is refused tells the scripts nothing", ctx do
    id = ctx.character.id + 1
    Application.put_env(:bezgelor_world, :unreadable_test, id)
    entity = %{ctx.entity | guid: BezgelorCore.EntityId.player(id)}

    assert {:error, :quests_unreadable} =
             Instance.enter(ctx.zone, entity, %{ctx.character | id: id}, connection())

    assert told(ctx.zone) == []
    assert info(ctx.zone, ctx.guid)
  end
end
