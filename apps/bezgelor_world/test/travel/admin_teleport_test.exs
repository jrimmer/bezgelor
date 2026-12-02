defmodule BezgelorWorld.Travel.AdminTeleportTest do
  @moduledoc """
  The admin Teleport button on an online character (`BezgelorWorld.Portal.teleport_character/2`):
  the player is moved in its own connection, from where it stands.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.EntityId
  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.Connection
  alias BezgelorProtocol.Handler.{CharacterSelectHandler, WorldEntryHandler}
  alias BezgelorWorld.Portal
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @world 625

  setup do
    {:ok, account} =
      Accounts.create_account("gmtp#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{name: "TpRealm", address: "127.0.0.1", port: 24000, type: :pve}),
          1
        )

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Movedby#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        level: 12,
        world_id: @world,
        world_zone_id: 0,
        location_x: 1.0,
        location_y: 2.0,
        location_z: 3.0
      })

    on_exit(fn -> InstanceSupervisor.stop_instance(@world, 1) end)
    {:ok, character: character, account: account}
  end

  # The test process is the player's connection: it enters the world, so its session is
  # registered to it, and answers the requests sent to it as the connection does.
  defp enter(account, character) do
    state = %Connection{
      connection_type: :world,
      state: :authenticated,
      buffer: <<>>,
      session_data: %{account_id: account.id}
    }

    {:reply_multi_world_encrypted, _, state} =
      CharacterSelectHandler.handle(<<character.id::little-64>>, state)

    {:reply_multi_world_encrypted, _, state} = WorldEntryHandler.handle(<<>>, state)
    state
  end

  defp ask(character_id, target, state) do
    task = Task.async(fn -> Portal.teleport_character(character_id, target) end)
    assert_receive {:run, from, ref, fun}, 2_000
    {result, _packets, state} = fun.(state)
    send(from, {ref, result})
    {Task.await(task), state}
  end

  test "an online character is moved from where it stands, keeping what the form leaves out", %{
    account: account,
    character: character
  } do
    state = enter(account, character)

    assert {{:ok, %{world_id: @world, position: {5.0, 2.0, 3.0}}}, state} =
             ask(character.id, %{location_x: 5.0}, state)

    assert {:ok, %{position: {5.0, 2.0, 3.0}}} =
             Instance.get_entity({@world, 1}, EntityId.player(character.id))

    _ = Connection.leave_world(state)
  end

  test "a move to another world needs a whole position", %{account: account, character: character} do
    state = enter(account, character)

    assert {{:error, :incomplete_position}, state} =
             ask(character.id, %{world_id: 22, location_x: 5.0}, state)

    assert {:ok, %{position: {1.0, 2.0, 3.0}}} =
             Instance.get_entity({@world, 1}, EntityId.player(character.id))

    _ = Connection.leave_world(state)
  end

  test "an offline character is left to the caller", %{character: character} do
    assert {:error, :offline} = Portal.teleport_character(character.id, %{location_x: 5.0})
  end
end
