defmodule BezgelorWorld.E2E.ExoLabSessionTest do
  @moduledoc """
  The Eldan Teleporter at the Terminite Mound (issue #383), over the wire: a headless client walks onto the pad
  of Exo-Lab 79 in the Hillscourge (Deradune, world 22), is carried under the hillside, walks off and back
  onto the pad inside and is carried out again. Every packet the server sends (the world change, the player's
  re-entry, the quest packets) is checked by the real client's parser; only the creature flood is left out.

  The quest part is "Turn Up the Heat" (5714): "Go to the Terminite Mound containing Exo-Lab 79", then
  "Enter Exo-Lab 79 using the Eldan Teleporter", credited by the zone the client reports after the teleport
  (the lab's Entrance, WorldZone 1293, inside Exo-Lab 79, WorldZone 1263).
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.EntityId
  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.{PacketWriter, TcpListener}
  alias BezgelorWorld.DayOne.Wire
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.TestClient
  alias BezgelorWorld.Zone.Instance

  @moduletag timeout: 600_000

  # "Go to the Terminite Mound containing Exo-Lab 79" (WorldLocation2 18741) and the pad in the mound's tunnel.
  @mound {-5059.0, -965.0, -1929.0}
  @door {-5040.0, -1006.0, -2044.0}
  # Where the way out lands: the door's map marker (WorldLocation2 18545), 17 units from the trigger unit.
  @door_marker {-5038.3, -1003.1, -2026.6}
  @pad_inside {-5026.0, -1197.0, -1998.0}
  @hillscourge 486
  @lab_entrance 1293
  @unchecked [:server_entity_create, :server_entity_command, :server_item_add]

  setup_all do
    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: BezgelorProtocol.Connection,
        handler_opts: [connection_type: :world],
        name: :e2e_exo_lab_listener
      )

    on_exit(fn -> TcpListener.stop(:e2e_exo_lab_listener) end)
    {:ok, port: TcpListener.get_port(:e2e_exo_lab_listener)}
  end

  setup do
    email = "e2eexo#{System.unique_integer([:positive])}@test.com"
    {:ok, account} = Accounts.create_account(email, "password123")
    session_key = :crypto.strong_rand_bytes(16)
    {:ok, account} = Accounts.update_session_key(account, Base.encode16(session_key))

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{name: "E2E", address: "127.0.0.1", port: 24000, type: :pve}),
          1
        )

    suffix =
      System.unique_integer([:positive])
      |> Integer.to_string()
      |> String.to_charlist()
      |> Enum.map(&(&1 + 49))
      |> to_string()

    {x, y, z} = @mound

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Exo" <> suffix,
        sex: 0,
        race: 1,
        class: 1,
        level: 12,
        faction_id: 166,
        world_id: 22,
        world_zone_id: @hillscourge,
        location_x: x,
        location_y: y,
        location_z: z
      })

    MemoryStore.reset(character.id)
    on_exit(fn -> MemoryStore.reset(character.id) end)

    {:ok, account: account, email: email, session_key: session_key, character: character}
  end

  defp log_in(ctx) do
    client =
      ctx.port
      |> TestClient.connect()
      |> TestClient.skip_oracle(@unchecked)
      |> TestClient.hello_realm(ctx.account.id, ctx.session_key, ctx.email)
      |> TestClient.send_packet(:client_character_list, <<>>)
      |> TestClient.expect(:server_character_list)
      |> elem(0)

    select =
      PacketWriter.new()
      |> PacketWriter.write_uint64(ctx.character.id)
      |> PacketWriter.to_binary()

    client = TestClient.send_packet(client, :client_character_select, select)
    {client, _} = TestClient.expect(client, :server_player_create, 30_000)
    client = loaded(client)
    %{client | inbox: Enum.reject(client.inbox, fn {op, _} -> op == :server_change_world end)}
  end

  # ClientEnteredWorld: the client finished loading the map.
  defp loaded(client) do
    client = TestClient.send_packet(client, :client_entered_world, <<0::little-16>>)
    {client, _} = TestClient.expect(client, :server_player_entered_world, 120_000)
    {client, _} = TestClient.collect(client, 300)
    client
  end

  # The client walks in hops (the server sees the way) and ends at `to`.
  defp walk(client, from, to) do
    d = distance(from, to)

    if d <= 40 do
      TestClient.send_packet(client, :client_entity_command, Wire.move(0, to))
    else
      {x, y, z} = from
      {tx, ty, tz} = to
      f = 40 / d
      next = {x + (tx - x) * f, y + (ty - y) * f, z + (tz - z) * f}
      client = TestClient.send_packet(client, :client_entity_command, Wire.move(0, next))
      Process.sleep(30)
      walk(client, next, to)
    end
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt(:math.pow(x1 - x2, 2) + :math.pow(y1 - y2, 2) + :math.pow(z1 - z2, 2))

  defp position(ctx) do
    {:ok, entity} = Instance.get_entity({22, 1}, EntityId.player(ctx.character.id))
    entity.position
  end

  defp eventually(fun, tries \\ 100, ms \\ 100) do
    Enum.find_value(1..tries, fn _ ->
      case fun.() do
        result when result not in [nil, false] -> result
        _ -> Process.sleep(ms) && nil
      end
    end)
  end

  defp accept(ctx, quest_id, objectives) do
    :ok =
      MemoryStore.save_quest(ctx.character.id, %{
        id: quest_id,
        state: 1,
        flags: 2,
        objectives: objectives,
        reset: nil
      })
  end

  test "walk onto the Eldan Teleporter at the Terminite Mound, arrive in Exo-Lab 79, and come back out",
       ctx do
    # "Turn Up the Heat": accepted, nothing done yet.
    accept(ctx, 5714, [0, 0, 0, 0])
    client = log_in(ctx)
    assert distance(position(ctx), @mound) < 5.0

    # The mound itself: "Go to the Terminite Mound containing Exo-Lab 79" is done on arriving there.
    client =
      TestClient.send_packet(
        client,
        :client_entity_command,
        Wire.move(0, {-5059.0, -965.0, -1930.0})
      )

    {client, update} = TestClient.expect(client, :server_quest_objective_update)
    assert {5714, 0, 1} = Wire.objective_update(update)

    # Down the tunnel to the pad (hops of 40 units); the pad carries the player under the hillside.
    client = walk(client, @mound, @door)
    # Within the world: moved in place behind a loading screen (no world change).
    {client, _} = TestClient.expect(client, :server_loading_screen, 30_000)

    inside =
      eventually(fn ->
        with p when p != nil <- safe_position(ctx),
             true <- p != @door and distance(p, @pad_inside) < 6.0,
             do: p
      end)

    assert inside,
           "the player is not at the pad inside Exo-Lab 79: #{inspect(safe_position(ctx))}"

    # The client reports the zone it stands in: the lab's Entrance, inside Exo-Lab 79: "Enter Exo-Lab 79 using the Eldan Teleporter".
    client =
      TestClient.send_packet(
        client,
        :client_zone_change,
        Wire.zone_change(@hillscourge, @lab_entrance)
      )

    {client, update} = TestClient.expect(client, :server_quest_objective_update)
    assert {5714, 1, 1} = Wire.objective_update(update)

    # Standing on the pad it arrived on does not send the player out again.
    {client, packets} = TestClient.collect(client, 600)
    refute Enum.any?(packets, fn {op, _} -> op == :server_change_world end)
    assert distance(position(ctx), @pad_inside) < 6.0

    # Walk off the pad and back onto it: out through the pad, to where it came in.
    {x, y, z} = @pad_inside
    away = {x, y, z + 18.0}
    client = walk(client, @pad_inside, away)
    Process.sleep(200)
    client = walk(client, away, @pad_inside)
    # Within the world: moved in place behind a loading screen (no world change).
    {client, _} = TestClient.expect(client, :server_loading_screen, 30_000)

    outside =
      eventually(fn ->
        with p when p != nil <- safe_position(ctx), true <- distance(p, @door_marker) < 6.0, do: p
      end)

    assert outside, "the player is not at the door of Exo-Lab 79: #{inspect(safe_position(ctx))}"

    TestClient.close(client)
  end

  # "Mitey Infestation" (5758): "Go to the Terminite Mound that contains Exo-Lab 78", then "Enter Exo-Lab 78 using the
  # Eldan Teleporter", an EnterArea that is done at the lab's pad inside (not at the door).
  @mound_78 {-5328.0, -967.0, -1700.0}
  @door_78 {-5365.0, -1005.0, -1801.0}
  @pad_78 {-5379.339, -1083.948, -1874.476}

  test "Mitey Infestation: 'Enter Exo-Lab 78 using the Eldan Teleporter' completes through the door, not at it",
       ctx do
    accept(ctx, 5758, [0, 0, 0])
    client = log_in(ctx)

    # The mound of Exo-Lab 78.
    client = walk(client, @mound, @mound_78)
    {client, update} = TestClient.expect(client, :server_quest_objective_update)
    assert {5758, 0, 1} = Wire.objective_update(update)

    # The door's marker is 14 units from the pad: standing there is not "entering".
    client = client |> TestClient.clear() |> walk(@mound_78, @door_78)

    # Within the world: moved in place behind a loading screen (no world change). The client moves again once it
    # has the control back (and has acknowledged it: what it sent before is ignored).
    {client, _} = TestClient.expect(client, :server_loading_screen, 30_000)
    {client, _} = TestClient.expect(client, :server_movement_control, 30_000)

    assert eventually(fn ->
             with p when p != nil <- safe_position(ctx), true <- distance(p, @pad_78) < 6.0, do: p
           end)

    # The client keeps sending its position: on the pad inside, the objective is done.
    {x, y, z} = @pad_78
    client = TestClient.send_packet(client, :client_entity_command, Wire.move(0, {x + 0.5, y, z}))
    {client, update} = TestClient.expect(client, :server_quest_objective_update)
    assert {5758, 1, 1} = Wire.objective_update(update)

    TestClient.close(client)
  end

  defp safe_position(ctx) do
    position(ctx)
  catch
    :exit, _ -> nil
  end
end
