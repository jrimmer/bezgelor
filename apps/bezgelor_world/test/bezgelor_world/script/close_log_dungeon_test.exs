defmodule BezgelorWorld.Script.CloseLogDungeonTest do
  @moduledoc """
  GitHub #2408: what tells a connection to record its last messages (`BezgelorProtocol.CloseLog`),
  in a real instance of Stormtalon's Lair (382): a boss's death, before anything the kill sends,
  and the end of the dungeon's own event (145). An ordinary creature's death tells it nothing, and
  neither does anything in an open world.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Script.Registry
  alias BezgelorWorld.Scripts.StormtalonsLair
  alias BezgelorWorld.Zone.InstanceHooks

  @world 382
  @aethros 17_166
  @stormtalon 17_163
  @bound [17_160, 33_405, 17_166, 32_703, 17_163, 33_406, 24_474, 34_711, 33_361, 33_362] ++
           [17_173, 34_702, 36_598, 67_379, 17_316, 34_707, 31_592, 34_712, 36_707]

  defp start_lair do
    creature_bindings =
      for id <- @bound, {m, a} <- Registry.lookup(:creature, id), do: {:creature, [id], m, a}

    map = {:map, [@world], StormtalonsLair, %{miniboss: :breeze_binder}}

    start_zone(
      world_id: @world,
      instance_id: 900_000 + System.unique_integer([:positive]),
      instance: %{kind: :dungeon, difficulty: 0, owner: {:solo, 1}},
      scripts: [map | creature_bindings]
    )
  end

  defp one!(zone, id) do
    found = fn ->
      zone
      |> creatures_of(id, {0.0, 0.0, 150.0}, 2_000.0)
      |> Enum.find(&(&1.ai.state != :dead))
    end

    eventually(found, 5_000) || flunk("no live #{id}")
  end

  # What the connection got from the kill up to the packet or message `last`, oldest first.
  defp kill(zone, creature, player, last) do
    _ = got()
    {:ok, :killed, _} = damage(zone, creature.entity.guid, player, creature.entity.health + 10)
    up_to(last)
  end

  defp up_to(last, acc \\ []) do
    case next(10_000) do
      nil -> flunk("no #{inspect(last)} after the kill: #{inspect(Enum.reverse(acc))}")
      ^last -> Enum.reverse([last | acc])
      other -> up_to(last, [other | acc])
    end
  end

  # What it has got so far.
  defp got(acc \\ []) do
    case next(0) do
      nil -> Enum.reverse(acc)
      message -> got([message | acc])
    end
  end

  defp next(timeout) do
    receive do
      {:sent, opcode, _, _} -> opcode
      {:connection_message, message} -> message
    after
      timeout -> nil
    end
  end

  defp index(messages, message), do: Enum.find_index(messages, &(&1 == message))

  test "a boss's death comes before the kill's messages, the completion after the event's end" do
    boss_killed = {:close_log, {:boss_killed, @world}}
    completed = {:close_log, {:completed, @world}}

    zone = start_lair()
    {x, y, z} = StormtalonsLair.arena()
    player = enter(zone, connection(), position: {x - 40.0, y, z}, character: [level: 20])
    assert eventually(fn -> match?(%{members: 1}, public_events(zone)[145]) end, 5_000)

    # Aethros is a boss but not the end of the dungeon.
    messages = kill(zone, one!(zone, @aethros), player, :server_experience_gained)
    assert Enum.count(messages, &(&1 == boss_killed)) == 1

    Instance.player_moved(zone, player, {x + 5.0, y, z}, {0.0, 0.0, 0.0})
    stormtalon = one!(zone, @stormtalon)
    refute completed in (messages ++ got())

    # The kill's credit and loot, the event's end, then the completion.
    messages = kill(zone, stormtalon, player, completed)
    assert Enum.count(messages, &(&1 == boss_killed)) == 1
    assert :server_experience_gained in messages
    assert :server_public_event_end in messages
    assert index(messages, boss_killed) < index(messages, :server_experience_gained)
    assert index(messages, :server_experience_gained) < index(messages, :server_public_event_end)
    assert script_errors(zone) == []
  end

  describe "the zone's connections are told" do
    setup do
      other = spawn_link(fn -> Process.sleep(:infinity) end)

      state = %{
        zone_id: @world,
        instance_id: 1,
        zone_data: %{instance: %{kind: :dungeon, difficulty: 0}},
        player_info: %{
          1 => %{connection: self()},
          2 => %{connection: other},
          3 => %{connection: nil}
        }
      }

      %{state: state, other: other}
    end

    test "all of them, of a success of the dungeon's own event only", ctx do
      InstanceHooks.completed(ctx.state, 145, :failure)
      InstanceHooks.completed(ctx.state, 145, :reset)
      refute_received {:close_log, _}

      InstanceHooks.completed(ctx.state, 145, :success)
      assert_received {:close_log, {:completed, @world}}
      assert {:messages, [{:close_log, _}]} = Process.info(ctx.other, :messages)
    end

    test "nothing in an open world, and nothing of a creature that is no boss", ctx do
      open = %{ctx.state | zone_data: %{}}
      InstanceHooks.completed(open, 145, :success)
      InstanceHooks.killed(open, %{creature_id: @stormtalon})
      InstanceHooks.killed(ctx.state, %{creature_id: 36_598})
      refute_received {:close_log, _}
    end
  end
end
