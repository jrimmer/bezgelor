defmodule BezgelorWorld.LiveEvents.MallFlowTest do
  @moduledoc """
  An Exile in Thayd through the real handlers: Winterfest switched on puts the event's units up
  and tells the client; the mall's entrance teleporter and Papa Phineas are held out, so nothing in
  the city leads into the mall. The test process is the player's connection.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.TestHelpers

  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.Connection
  alias BezgelorProtocol.Handler.{CharacterSelectHandler, WorldEntryHandler}
  alias BezgelorWorld.{Instances, LiveEvents}
  alias BezgelorWorld.Instances.Manager
  alias BezgelorWorld.Zone.InstanceSupervisor

  @thayd 51
  # WorldLocation2 49203, where the Thayd teleporter stands.
  @pad {3717.8, -834.3, -1650.9}

  setup do
    before = {LiveEvents.scheduled(), LiveEvents.overrides()}
    Application.put_env(:bezgelor_world, :live_events, [])
    Application.put_env(:bezgelor_world, :live_event_overrides, %{})
    Application.delete_env(:bezgelor_world, :live_event_calendar_on)

    {:ok, account} =
      Accounts.create_account("mall#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{
            name: "MallRealm",
            address: "127.0.0.1",
            port: 24000,
            type: :pve
          }),
          1
        )

    {x, y, z} = @pad

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Malltester#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        level: 20,
        world_id: @thayd,
        world_zone_id: 4408,
        location_x: x + 1.0,
        location_y: y,
        location_z: z
      })

    on_exit(fn ->
      Application.delete_env(:bezgelor_world, :live_event_calendar_on)
      {scheduled, overrides} = before
      Application.put_env(:bezgelor_world, :live_events, scheduled)
      Application.put_env(:bezgelor_world, :live_event_overrides, overrides)

      for {world, id} <- Enum.map(Instances.list(), & &1.key) ++ [{@thayd, 1}] do
        Instances.force_reset({world, id})
        InstanceSupervisor.stop_instance(world, id)
      end
    end)

    # Thayd's world is the whole continent: let its zone load before anyone enters it.
    {:ok, pid} = InstanceSupervisor.start_instance(@thayd, 1, %{id: @thayd, name: "Alizar"})
    :sys.get_state(pid, 120_000)

    state = %Connection{
      connection_type: :world,
      state: :authenticated,
      buffer: <<>>,
      session_data: %{account_id: account.id}
    }

    {:ok, character: character, state: state}
  end

  defp log_in(state, character) do
    {:reply_multi_world_encrypted, [{:server_world_enter, _} | _], state} =
      CharacterSelectHandler.handle(<<character.id::little-64>>, state)

    enter_world(state)
  end

  defp enter_world(state) do
    {:reply_multi_world_encrypted, packets, state} = WorldEntryHandler.handle(<<>>, state)
    assert {:server_player_entered_world, _} = List.last(packets)
    _ = Manager.call(:list)
    state
  end

  defp creatures(key) do
    pid = BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key)
    :sys.get_state(pid).zone_creatures.creatures
  end

  defp unit(key, creature_id),
    do:
      Enum.find_value(creatures(key), fn {guid, c} ->
        c.entity.creature_id == creature_id && guid
      end)

  # The packets and messages this connection has had since the last call.
  defp mailbox(acc \\ []) do
    receive do
      message -> mailbox([message | acc])
    after
      100 -> Enum.reverse(acc)
    end
  end

  # ServerPublicEventTriggerUiUpdates sent to us: {public event id, start}.
  defp updates(messages) do
    for {:"$gen_cast",
         {:send_packet, :server_public_event_trigger_ui_updates,
          <<id::little-32, start, _::binary>>}} <-
          messages,
        do: {id, Bitwise.band(start, 1) == 1}
  end

  test "switch on: the capital shows the event's units and no way into the mall", %{
    character: character,
    state: state
  } do
    _state = log_in(state, character)
    assert unit({@thayd, 1}, 72_585) == nil
    assert updates(mailbox()) == []

    :ok = LiveEvents.override("winterfest", :on)
    wait_until(fn -> unit({@thayd, 1}, 72_585) != nil end)

    # The mall's entrance teleporter and Papa Phineas are held out of this build.
    assert unit({@thayd, 1}, 68_654) == nil
    assert unit({@thayd, 1}, 68_652) == nil
    assert updates(mailbox()) == [{671, true}]

    :ok = LiveEvents.override("winterfest", :off)
    wait_until(fn -> unit({@thayd, 1}, 72_585) == nil end)
    assert updates(mailbox()) == [{671, false}]
  end
end
