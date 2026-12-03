defmodule BezgelorWorld.E2E.ExpeditionEntrySessionTest do
  @moduledoc """
  The quests that send a player into an expedition count the arrival, over the wire: "Expedition: Lost in the
  Ring" (9873, EnterZone 4618, "Use the ship to reach Fragment Zero") and "Expedition: The Steady Traveler" (6426,
  EnterZone 1582, "Use the transport ship to reach the Steady Traveler").

  The instances' worlds have no zone map, so the server takes the zone from the client's ClientZoneChange. After
  a world change the client sent that report while the world was still loading (the session had no world, so it
  was dropped) and did not repeat it: a player who stayed in the arrival zone never entered it, and the step
  never counted (17 characters held 9873 at 0 on the live server). Now the instance start's WorldLocation2 gives
  the arrival zone (Fragment Zero's 48725 is in 4619, inside 4618; Outpost M-13's 16970 in 1540, inside 1183 and
  1582), and the world entry enters it. These clients send no ClientZoneChange at all.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.EntityId
  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.{PacketWriter, TcpListener}
  alias BezgelorWorld.Instances
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.TestClient
  alias BezgelorWorld.Zone.Instance

  @moduletag timeout: 600_000
  @unchecked [:server_entity_create, :server_entity_command, :server_item_add]

  setup_all do
    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: BezgelorProtocol.Connection,
        handler_opts: [connection_type: :world],
        name: :e2e_expedition_entry_listener
      )

    on_exit(fn -> TcpListener.stop(:e2e_expedition_entry_listener) end)
    {:ok, port: TcpListener.get_port(:e2e_expedition_entry_listener)}
  end

  setup do
    Application.put_env(:bezgelor_world, :gm_commands_for_all, true)

    on_exit(fn ->
      Application.delete_env(:bezgelor_world, :gm_commands_for_all)
      for i <- Instances.list(), do: Instances.force_reset(i.key)
    end)

    :ok
  end

  # A character in the open world: `faction` 167 Exile (Celestion) or 166 Dominion (Deradune).
  defp player(faction, world_id, zone_id, {x, y, z}) do
    email = "e2eentry#{System.unique_integer([:positive])}@test.com"
    {:ok, account} = Accounts.create_account(email, "password123")
    session_key = :crypto.strong_rand_bytes(16)
    {:ok, account} = Accounts.update_session_key(account, Base.encode16(session_key))

    realm =
      List.first(Realms.list_realms()) ||
        elem(Realms.create_realm(%{name: "E2E", address: "127.0.0.1", port: 24000, type: :pve}), 1)

    suffix =
      System.unique_integer([:positive]) |> Integer.to_string() |> String.to_charlist() |> Enum.map(&(&1 + 49)) |> to_string()

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Entry" <> suffix,
        sex: 0,
        race: 1,
        class: 1,
        level: 14,
        faction_id: faction,
        world_id: world_id,
        world_zone_id: zone_id,
        location_x: x,
        location_y: y,
        location_z: z
      })

    MemoryStore.reset(character.id)
    on_exit(fn -> MemoryStore.reset(character.id) end)
    %{account: account, email: email, session_key: session_key, character: character}
  end

  defp enter(port, p) do
    client =
      port
      |> TestClient.connect()
      |> TestClient.skip_oracle(@unchecked)
      |> TestClient.hello_realm(p.account.id, p.session_key, p.email)
      |> TestClient.send_packet(:client_character_list, <<>>)
      |> TestClient.expect(:server_character_list)
      |> elem(0)

    select = PacketWriter.new() |> PacketWriter.write_uint64(p.character.id) |> PacketWriter.to_binary()
    client = TestClient.send_packet(client, :client_character_select, select)
    {client, _} = TestClient.expect(client, :server_player_create, 30_000)
    client = loaded(client)
    %{client | inbox: Enum.reject(client.inbox, fn {op, _} -> op == :server_change_world end)}
  end

  defp loaded(client) do
    client = TestClient.send_packet(client, :client_entered_world, <<0::little-16>>)
    {client, _} = TestClient.expect(client, :server_player_entered_world, 120_000)
    {client, _} = TestClient.collect(client, 300)
    client
  end

  defp chat(client, text) do
    payload =
      PacketWriter.new()
      |> PacketWriter.write_bits(1, 14)
      |> PacketWriter.write_uint64(0)
      |> PacketWriter.write_wide_string(text)
      |> PacketWriter.write_bits(0, 5)
      |> PacketWriter.write_uint16(0)
      |> PacketWriter.to_binary()

    TestClient.send_packet(client, :client_chat, payload)
  end

  defp eventually(fun, tries \\ 100, ms \\ 100) do
    Enum.find_value(1..tries, fn _ ->
      case fun.() do
        result when result not in [nil, false] -> result
        _ -> Process.sleep(ms) && nil
      end
    end)
  end

  defp holding(p, quest_id) do
    :ok = MemoryStore.save_quest(p.character.id, %{id: quest_id, state: 1, flags: 2, objectives: [0], reset: nil})
  end

  defp progress(p, quest_id) do
    case Enum.find(MemoryStore.load(p.character.id), &(&1.id == quest_id)) do
      %{objectives: [n | _]} -> n
      _ -> nil
    end
  end

  # Into the instance of `world` by its entrance, the client reporting no zone; returns the client.
  defp into(client, p, world) do
    client = chat(client, "!instance enter #{world}")
    {client, <<low, high, _::binary>>} = TestClient.expect(client, :server_change_world, 30_000)
    assert Bitwise.band(low + high * 256, 0x7FFF) == world
    client = loaded(client)
    assert {:ok, _} = Instance.get_entity(instance_key(world), EntityId.player(p.character.id))
    client
  end

  defp instance_key(world) do
    [instance] = Enum.filter(Instances.list(), &(&1.world_id == world))
    instance.key
  end

  test "Lost in the Ring: arriving on Fragment Zero counts 'Use the ship to reach Fragment Zero'", ctx do
    p = player(167, 51, 1570, {1065.94, -949.04, -2482.21})
    holding(p, 9873)
    client = enter(ctx.port, p)
    assert progress(p, 9873) == 0

    client = into(client, p, 3180)
    assert eventually(fn -> progress(p, 9873) == 1 end), "9873: #{inspect(progress(p, 9873))}"

    {client, _} = TestClient.collect(client, 300)
    TestClient.close(client)
  end

  test "The Steady Traveler: arriving on the ship counts 'Use the transport ship to reach the Steady Traveler'", ctx do
    p = player(166, 22, 484, {-4881.05, -930.88, -95.77})
    holding(p, 6426)
    client = enter(ctx.port, p)
    assert progress(p, 6426) == 0

    client = into(client, p, 1319)
    assert eventually(fn -> progress(p, 6426) == 1 end), "6426: #{inspect(progress(p, 6426))}"

    {client, _} = TestClient.collect(client, 300)
    TestClient.close(client)
  end
end
