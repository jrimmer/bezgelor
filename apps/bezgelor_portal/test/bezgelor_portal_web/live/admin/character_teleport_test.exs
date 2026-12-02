defmodule BezgelorPortalWeb.Admin.CharacterTeleportTest do
  @moduledoc """
  The admin character page's Teleport button: an online character is moved in the game, an
  offline one has its saved place changed, and a refusal is said and changes nothing.
  """
  use BezgelorPortalWeb.AdminLiveCase, async: false

  alias BezgelorDb.{Accounts, Authorization, Characters, Realms}
  alias BezgelorWorld.WorldManager

  @moduletag permissions: ["characters.view", "characters.teleport"]

  defp character do
    {:ok, owner} =
      Accounts.create_account("tp#{System.unique_integer([:positive])}@test.local", "password")

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{name: "Portal", address: "127.0.0.1", port: 24000, type: :pve}),
          1
        )

    {:ok, character} =
      Characters.create_character(owner.id, %{
        realm_id: realm.id,
        name: "Tele#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        level: 3,
        faction_id: 167,
        world_id: 426,
        world_zone_id: 35,
        location_x: 1.0,
        location_y: 2.0,
        location_z: 3.0
      })

    character
  end

  # A stand-in for the player's connection: it answers a request to run in it with `reply`.
  defp online(character, reply) do
    pid = spawn_link(fn -> answer(reply) end)
    :ok = WorldManager.register_session(character.account_id, character.id, character.name, pid)
    on_exit(fn -> WorldManager.unregister_session(character.account_id) end)
  end

  defp answer(reply) do
    receive do
      {:run, from, ref, _fun} ->
        send(from, {ref, reply})
        answer(reply)
    end
  end

  defp teleport(conn, character, params) do
    {:ok, view, _html} = live(conn, ~p"/admin/characters/#{character.id}")
    view |> element("button", "Teleport") |> render_click()
    view |> form("#teleport-modal form[phx-submit=teleport]", params) |> render_submit()
  end

  defp stored(character), do: Characters.get_character(character.id)

  defp audited(admin),
    do:
      Authorization.list_audit_log(admin_id: admin.id)
      |> Enum.filter(&(&1.action == "character.teleport"))

  test "an offline character's saved place is changed", %{conn: conn, admin: admin} do
    character = character()
    html = teleport(conn, character, %{x: "10.5"})

    assert html =~ "will appear there at the next login"
    assert %{location_x: 10.5, location_y: 2.0, world_id: 426} = stored(character)
    assert [_] = audited(admin)
  end

  test "an online character is moved in the game, not just saved", %{conn: conn, admin: admin} do
    character = character()
    online(character, {:ok, %{world_id: 426, position: {10.5, 2.0, 3.0}}})
    html = teleport(conn, character, %{x: "10.5"})

    assert html =~ "is online and has been moved"
    # The connection saves its own place; the page writes nothing over it.
    assert %{location_x: 1.0} = stored(character)
    assert [_] = audited(admin)
  end

  test "a refused move says why and changes nothing", %{conn: conn, admin: admin} do
    character = character()
    online(character, {:error, :dead})
    html = teleport(conn, character, %{x: "10.5"})

    assert html =~ "Not moved"
    assert html =~ "is dead"
    refute html =~ "has been moved"
    assert %{location_x: 1.0} = stored(character)
    assert [] = audited(admin)
  end
end
