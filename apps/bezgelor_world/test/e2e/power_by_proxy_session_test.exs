defmodule BezgelorWorld.E2E.PowerByProxySessionTest do
  @moduledoc """
  "Power by Proxy" (9086 Exile, 9089 Dominion; issue #2436) over the wire, part 1: a character who holds the
  quest walks up to Drusera's portal in Thayd or Illium, clicks it and arrives in world 2967, whichever of its
  first steps they had reached; a relog, a death, leaving early and coming back; two group members.

  The quest states are the rows a live server keeps (`DbStore`), written as those characters have them.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.EntityId
  alias BezgelorDb.Quests
  alias BezgelorProtocol.{PacketWriter, TcpListener}
  alias BezgelorWorld.{GroupRun, Instances, TestClient}
  alias BezgelorWorld.Zone.Instance

  @moduletag timeout: 900_000

  @world 2967
  @event 512
  @arrival {238.214, -934.071, 90.34}
  @rift 54_352
  # Its activate spell, a yes/no window (castMethod 5).
  @rift_spell 70_176
  # {quest, faction, city world, zone, portal, where the player starts, 25 m from the portal's marker, the marker}
  @exile {9086, 167, 51, 2957, 56_259, {3930.73, -817.66, -2663.23}, {3955.73, -817.66, -2663.23}}
  @dominion {9089, 166, 22, 2191, 56_258, {-3654.95, -851.3, -1049.35},
             {-3679.95, -851.3, -1049.35}}

  setup_all do
    {:ok, _} =
      TcpListener.start_link(
        port: 0,
        handler: BezgelorProtocol.Connection,
        handler_opts: [connection_type: :world],
        name: :e2e_power_by_proxy_listener
      )

    on_exit(fn -> TcpListener.stop(:e2e_power_by_proxy_listener) end)
    {:ok, port: TcpListener.get_port(:e2e_power_by_proxy_listener)}
  end

  setup do
    GroupRun.db_store!()

    settings = [
      gm_commands_for_all: true,
      death_penalty: :gentle,
      death_overrides: %{countdown_ms: 1_000}
    ]

    saved = for {key, _} <- settings, do: {key, Application.fetch_env(:bezgelor_world, key)}
    for {key, value} <- settings, do: Application.put_env(:bezgelor_world, key, value)

    on_exit(fn ->
      for {key, was} <- saved do
        case was do
          {:ok, value} -> Application.put_env(:bezgelor_world, key, value)
          :error -> Application.delete_env(:bezgelor_world, key)
        end
      end

      for i <- Instances.list(), do: Instances.force_reset(i.key)
    end)
  end

  # A character of the side near its portal, with the quest open at `objectives`.
  defp holder({quest, faction, world, zone, _, at, _}, n, objectives) do
    p = GroupRun.player("Proxy", n, 1, 45, faction, at: {world, zone, at})
    {:ok, _} = Quests.save_quest_state(p.character.id, quest, :accepted, objectives, 2)
    p
  end

  defp progress(p, quest) do
    row = Quests.get_quest(p.character.id, quest)
    {row.state, for(o <- row.progress["objectives"], do: o["current"])}
  end

  # Walk to the portal and click it (ClientEntityInteract, InteractionType InstancePortal); the client loads
  # the instance.
  defp go_in(client, {_, _, world, _, portal, _, marker}) do
    client = GroupRun.move(client, marker)
    Process.sleep(500)

    unit =
      GroupRun.until(
        fn ->
          {world, 1}
          |> Instance.creatures_in_range(marker, 10.0, false)
          |> Enum.find(&(&1.entity.creature_id == portal))
        end,
        "portal #{portal} at its marker"
      )

    payload =
      PacketWriter.new()
      |> PacketWriter.write_uint32(unit.entity.guid)
      |> PacketWriter.write_bits(Instances.interaction_type(), 7)
      |> PacketWriter.to_binary()

    client = TestClient.send_packet(client, :client_entity_interact, payload)
    {client, @world} = GroupRun.change_world(client)
    {client, _} = TestClient.expect(client, :server_instance_settings)
    GroupRun.loaded(client)
  end

  # The instance the player is in, once the zone has them.
  defp inside(p) do
    GroupRun.until(
      fn ->
        _ = Instances.Manager.call(:list)
        found = Enum.find(Instances.list(), &Map.has_key?(&1.occupants, p.character.id))
        found && position(found.key, p) && found.key
      end,
      "the character in an instance"
    )
  end

  defp position(zone, p) do
    case Instance.get_entity(zone, EntityId.player(p.character.id)) do
      {:ok, %{position: position}} -> position
      _ -> nil
    end
  end

  defp near?(nil, _to), do: false

  defp near?({x, y, z}, {tx, ty, tz}),
    do: abs(x - tx) < 2 and abs(y - ty) < 3 and abs(z - tz) < 2

  defp event(zone), do: GroupRun.public_event(zone, @event)
  defp no_errors(zone), do: assert(Instance.scripts(zone, :errors) == [])

  defp stored(p, quest, state),
    do:
      GroupRun.until(
        fn -> progress(p, quest) == {:accepted, state} end,
        "#{inspect(state)} saved"
      )

  for {side, name} <- [{@exile, "Exile"}, {@dominion, "Dominion"}] do
    test "#{name}: each saved state goes on through the portal, and none is done by arriving",
         ctx do
      side = unquote(Macro.escape(side))
      quest = elem(side, 0)

      for {objectives, n} <- Enum.with_index([[0, 0, 0], [1, 0, 0], [1, 1, 0]], 1) do
        p = holder(side, n, objectives)
        client = ctx.port |> GroupRun.enter(p) |> go_in(side)
        zone = inside(p)
        assert near?(position(zone, p), @arrival)
        stored(p, quest, [1, 1, 0])

        GroupRun.until(fn -> match?(%{status: :active, members: 1}, event(zone)) end, "event 512")
        {client, _} = TestClient.collect(client, 1_000)
        assert progress(p, quest) == {:accepted, [1, 1, 0]}
        no_errors(zone)
        TestClient.close(client)
      end
    end

    test "#{name}: a relog, a death, leaving by the Escape Rift and coming back", ctx do
      side = unquote(Macro.escape(side))
      {quest, _, city, _, _, _, marker} = side
      p = holder(side, 1, [1, 0, 0])
      client = ctx.port |> GroupRun.enter(p) |> go_in(side)
      zone = inside(p)
      stored(p, quest, [1, 1, 0])

      # A relog where the player stands: the same instance, the same run of the event.
      spot = {232.0, -934.5, 84.0}
      client = GroupRun.move(client, spot)
      GroupRun.until(fn -> near?(position(zone, p), spot) end, "the walk")
      GroupRun.until(fn -> match?(%{members: 1}, event(zone)) end, "event 512")
      ran = event(zone).elapsed_ms
      TestClient.close(client)
      GroupRun.until(fn -> position(zone, p) == nil end, "the logout")
      client = GroupRun.enter(ctx.port, p)
      assert inside(p) == zone
      assert near?(position(zone, p), spot)
      GroupRun.until(fn -> match?(%{members: 1}, event(zone)) end, "the event after the relog")
      assert event(zone).elapsed_ms > ran
      assert progress(p, quest) == {:accepted, [1, 1, 0]}

      # A death: Wake at Holo-Crypt is the arrival.
      client = die_and_wake(client)
      GroupRun.until(fn -> near?(position(zone, p), @arrival) end, "the wake at the arrival")

      # Out by the rift, with its yes/no window: back at the portal in the city.
      client = use_rift(client, zone)
      {client, ^city} = GroupRun.change_world(client)
      client = GroupRun.loaded(client)
      GroupRun.until(fn -> near?(position({city, 1}, p), marker) end, "back at the portal")
      assert progress(p, quest) == {:accepted, [1, 1, 0]}

      # And in again: the instance is still there.
      client = go_in(client, side)
      assert inside(p) == zone
      assert progress(p, quest) == {:accepted, [1, 1, 0]}
      no_errors(zone)
      TestClient.close(client)
    end
  end

  test "two group members at different steps share one instance and one run", ctx do
    a = holder(@exile, 1, [0, 0, 0])
    b = holder(@exile, 2, [1, 1, 0])
    {leader, [member]} = GroupRun.logged_in_group(ctx.port, [a, b])
    leader = go_in(leader, @exile)
    zone = inside(a)
    GroupRun.until(fn -> match?(%{members: 1}, event(zone)) end, "event 512")

    member = go_in(member, @exile)
    assert inside(b) == zone
    GroupRun.until(fn -> match?(%{members: 2}, event(zone)) end, "both in the event")
    for p <- [a, b], do: stored(p, 9086, [1, 1, 0])

    # One leaves early; the other's run goes on.
    member = GroupRun.chat(member, "!instance leave")
    {member, 51} = GroupRun.change_world(member)
    member = GroupRun.loaded(member)
    GroupRun.until(fn -> match?(%{status: :active, members: 1}, event(zone)) end, "one left")
    no_errors(zone)
    Enum.each([leader, member], &TestClient.close/1)
  end

  defp die_and_wake(client) do
    client = client |> TestClient.clear() |> GroupRun.chat("!death kill")
    {client, _} = TestClient.expect(client, :server_resurrection_show, 10_000)
    # (the countdown before the choice)
    Process.sleep(1_200)

    accept =
      PacketWriter.new()
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_bits(0x02, 7)
      |> PacketWriter.write_bits(0, 32)
      |> PacketWriter.to_binary()

    client =
      client |> TestClient.clear() |> TestClient.send_packet(:client_resurrect_accept, accept)

    {client, @world} = GroupRun.change_world(client)
    GroupRun.loaded(client)
  end

  # Walk up to the rift and use it (ClientActivateUnitCast); its window opens with ServerSpellStart and is
  # answered as the client does, 3 when it starts and 1 for a yes (ClientSpellClientSideInteraction).
  defp use_rift(client, zone) do
    [rift] = GroupRun.wait_alive(zone, @rift)
    {x, y, z} = rift.entity.position
    client = client |> GroupRun.move({x - 1.5, y, z - 1.5}) |> TestClient.clear()

    client =
      TestClient.send_packet(
        client,
        :client_activate_unit_cast,
        <<1::little-32, rift.entity.guid::little-32>>
      )

    {client, cast_id} = rift_window(client)

    Enum.reduce([3, 1], client, fn response, client ->
      payload =
        PacketWriter.new()
        |> PacketWriter.write_bits(cast_id, 32)
        |> PacketWriter.write_bits(response, 3)
        |> PacketWriter.write_bits(0, 32)
        |> PacketWriter.flush_bits()
        |> PacketWriter.to_binary()

      TestClient.send_packet(client, :client_spell_client_side_interaction, payload)
    end)
  end

  # The server's cast id of the rift's spell (others' casts pass by first).
  defp rift_window(client) do
    {client, <<cast_id::little-32, spell::little-32, _::binary>>} =
      TestClient.expect(client, :server_spell_start, 10_000)

    if Bitwise.band(spell, 0x3FFFF) == @rift_spell,
      do: {client, cast_id},
      else: rift_window(client)
  end
end
