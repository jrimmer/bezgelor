defmodule BezgelorWorld.Quest.LeaveNoManBehindTest do
  @moduledoc """
  "Leave No Man Behind" (4799, Noxbane Prison Camp in Galeras, #3035) as a recording of the retail quest shows it
  (`BezgelorWorld.Scripts.LeaveNoManBehind`): a hacked panel opens its pen, the four captives run out and count four,
  and Kendra Fellrock thanks the player and runs off.
  """
  use BezgelorWorld.ScriptCase, async: false

  # A zone of world 51 can take up to a minute to load on a loaded machine, and the setup counts in the test's time.
  @moduletag timeout: 180_000

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.LeaveNoManBehind

  @quest 4799
  @panel 22_429
  @gate 17_803
  @captives [17_767, 17_768, 17_769, 17_770]
  @cage 17_917
  @caged 17_799
  @kendra 17_802
  @middle {4684.0, -881.8, -3100.0}
  @at_cage {4744.7, -881.8, -3182.5}
  @patience 30_000

  setup do
    id = 86_000 + 10 * System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 51,
        instance_id: 890_000 + System.unique_integer([:positive]),
        # (as on a live server)
        scripts: nil,
        load_timeout: 240_000
      )

    accept(id)
    conn = connection()
    guid = enter(zone, conn, id: id, position: @middle, character: [level: 16], health: 5_000_000)
    {:ok, id: id, zone: zone, guid: guid, conn: conn}
  end

  test "the camp has a panel at each of six pens of four captives, and one cage", c do
    assert length(creatures_of(c.zone, @panel, @middle, 80.0)) == 6
    assert [cage] = creatures_of(c.zone, @cage, @at_cage, 30.0)
    assert Context.distance(cage.entity.position, {4744.83, -881.94, -3185.9}) < 0.1

    for pen <- LeaveNoManBehind.pens() do
      assert panel(c, pen)
      assert length(captives(c, pen)) == 4
    end
  end

  test "each hack frees four, and the third does the step", c do
    for {pen, done} <- Enum.zip(LeaveNoManBehind.pens(), [4, 8, 10]) do
      hack(c, pen)

      assert eventually(fn -> hd(objectives(c.id)) == done end, @patience),
             inspect(objectives(c.id))
    end

    assert script_errors(c.zone) == []
  end

  test "a panel hacked again while its pen is open counts nothing", c do
    pen = hd(LeaveNoManBehind.pens())
    hack(c, pen)
    assert eventually(fn -> hd(objectives(c.id)) == 4 end, @patience)
    hack(c, pen)
    Process.sleep(500)
    assert hd(objectives(c.id)) == 4
    assert length(own(c, @gate)) == 1
  end

  test "the gate opens for the player, and the captives run out through it and are gone", c do
    for pen <- LeaveNoManBehind.pens() do
      inside = for u <- captives(c, pen), do: u.entity.guid

      # (told to the script itself: with the step done by three panels, the other three are no longer offered)
      panel = Map.take(panel_unit(c, pen).entity, [:guid, :creature_id, :position])
      trigger(c.zone, map_script(c), :on_activate, [%{guid: c.guid}, panel, :activate])

      assert eventually(
               fn -> Enum.any?(own(c, @gate), &(near?(&1, pen.gate, 0.1) and &1[:door_open])) end,
               @patience
             )

      runners = eventually(fn -> (r = runners(c)) |> length() == 4 && r end, @patience)
      assert runners
      # They stand where the captives stood, and then leave the pen by the gate.
      for r <- runners, do: assert(Enum.any?(captives(c, pen), &near?(&1, r.spawn_position, 0.1)))
      assert eventually(fn -> Enum.all?(inside, &hidden?(c, &1)) end, @patience)
      assert eventually(fn -> runners(c) == [] end, @patience)
      # For everybody else they are there still.
      assert length(captives(c, pen)) == 4
    end

    refute Enum.any?(LeaveNoManBehind.pens(), &hidden?(c, panel(c, &1)))
    assert script_errors(c.zone) == []
  end

  test "Kendra thanks the player from the open cage and runs off, and the Warden calls", c do
    Instance.player_moved(c.zone, c.guid, @at_cage, nil)
    [cage] = creatures_of(c.zone, @cage, @at_cage, 10.0)
    [caged] = creatures_of(c.zone, @caged, @at_cage, 10.0)
    Instance.activate_unit(c.zone, c.guid, cage.entity.guid)

    assert eventually(fn -> Enum.at(objectives(c.id), 1) == 1 end, @patience)
    kendra = eventually(fn -> List.first(own(c, @kendra)) end, @patience)
    assert kendra
    assert near?(kendra, caged.entity.position, 0.1)
    assert Enum.any?(actions(c.zone), &match?({_, {:say, _, {:text_id, 307_178}}}, &1))

    assert Enum.any?(
             actions(c.zone),
             &match?({_, {:talking_head, _, {:text, 169_156, 17_921}}}, &1)
           )

    assert eventually(fn -> hidden?(c, caged.entity.guid) end, @patience)
    refute hidden?(c, cage.entity.guid)
    assert eventually(fn -> own(c, @kendra) == [] end, @patience)
    assert script_errors(c.zone) == []
  end

  test "with Kendra free first, the captives of the last pen still run", c do
    accept(c.id, [6, 1, 0])
    Instance.leave(c.zone, c.guid)
    guid = enter(c.zone, connection(), id: c.id, position: @middle, character: [level: 16])
    c = %{c | guid: guid}
    hack(c, hd(LeaveNoManBehind.pens()))
    assert eventually(fn -> quest(c.id).state == 2 end, @patience)
    assert eventually(fn -> length(runners(c)) == 4 end, @patience)
    refute Enum.any?(runners(c), &hidden?(c, &1.entity.guid))
  end

  test "a failed hack sets off the alarm: a light at the panel and one sentry, who attacks", c do
    pen = hd(LeaveNoManBehind.pens())
    {x, z} = pen.panel
    fail = fn -> hack(c, pen, 0) end
    fail.()
    at = {x, -879.9, z}
    assert eventually(fn -> length(creatures_of(c.zone, 23_352, at, 1.0)) == 1 end, @patience)

    assert eventually(
             fn -> match?([%{ai: %{state: :combat}}], creatures_of(c.zone, 23_357, at, 30.0)) end,
             @patience
           )

    fail.()
    Process.sleep(300)
    assert length(creatures_of(c.zone, 23_357, at, 30.0)) == 1
    assert hd(objectives(c.id)) == 0
    assert script_errors(c.zone) == []
  end

  test "a dropped quest shuts the pens, also one dropped away from the zone", c do
    pen = hd(LeaveNoManBehind.pens())
    inside = for u <- captives(c, pen), do: u.entity.guid
    hack(c, pen)
    assert eventually(fn -> Enum.all?(inside, &hidden?(c, &1)) end, @patience)
    Instance.quest_abandon(c.zone, c.guid, @quest)

    assert eventually(
             fn -> own(c, @gate) == [] and not Enum.any?(inside, &hidden?(c, &1)) end,
             @patience
           )

    assert open(c) == %{}

    accept(c.id)
    Instance.leave(c.zone, c.guid)

    c = %{
      c
      | guid: enter(c.zone, connection(), id: c.id, position: @middle, character: [level: 16])
    }

    hack(c, pen)
    assert eventually(fn -> hd(objectives(c.id)) == 4 end, @patience)
    Instance.leave(c.zone, c.guid)
    MemoryStore.reset(c.id)

    c = %{
      c
      | guid: enter(c.zone, connection(), id: c.id, position: @middle, character: [level: 16])
    }

    assert eventually(fn -> open(c) == %{} and own(c, @gate) == [] end, @patience)
  end

  test "a player who comes back finds the pen they opened open and empty", c do
    pen = hd(LeaveNoManBehind.pens())
    inside = for u <- captives(c, pen), do: u.entity.guid
    zone = zone_pid(c.zone)
    hack(c, pen)
    assert eventually(fn -> Enum.all?(inside, &hidden?(c, &1)) end, @patience)
    Instance.leave(c.zone, c.guid)

    c = %{
      c
      | guid: enter(c.zone, connection(), id: c.id, position: @middle, character: [level: 16])
    }

    assert eventually(
             fn -> Enum.all?(inside, &hidden?(c, &1)) and length(own(c, @gate)) == 1 end,
             @patience
           )

    assert zone_pid(c.zone) == zone
  end

  defp accept(id, objectives \\ [0, 0, 0]),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 2,
        objectives: objectives,
        checklist: %{},
        reset: nil
      })

  defp hack(c, pen, answer \\ 1) do
    {x, z} = pen.panel
    Instance.player_moved(c.zone, c.guid, {x, -881.8, z}, nil)
    # (a press within the global cooldown of the hack before opens no window)
    assert eventually(fn -> press(c, panel(c, pen), answer) end, @patience)
  end

  # The client's window of the panel's spell (two presses at 1 s and 2 s), answered: started, then 1 passed or 0 failed.
  # A press the server refuses opens none.
  defp press(c, unit, answer) do
    Instance.activate_unit(c.zone, c.guid, unit, :cast, 1)
    _ = Instance.info(c.zone)

    if cast_id = window() do
      Instance.client_side_interaction(c.zone, c.guid, cast_id, 3)
      Instance.client_side_interaction(c.zone, c.guid, cast_id, answer)
      true
    end
  end

  # The cast of the panel's spell (ServerSpellStart: cast 32, Spell4 18), or nil.
  defp window do
    receive do
      {:sent, :server_spell_start, payload, _} ->
        r = PacketReader.new(payload)
        {:ok, cast_id, r} = PacketReader.read_bits(r, 32)
        {:ok, spell4_id, _} = PacketReader.read_bits(r, 18)
        if spell4_id == 30_055, do: cast_id, else: window()
    after
      500 -> nil
    end
  end

  defp panel(c, pen), do: panel_unit(c, pen).entity.guid

  defp panel_unit(c, %{panel: {x, z}}) do
    [u] = creatures_of(c.zone, @panel, {x, -879.9, z}, 1.0)
    u
  end

  # The captives everybody sees in the pen.
  defp captives(c, pen) do
    for id <- @captives,
        u <- creatures_of(c.zone, id, pen.middle, 6.0),
        u.spawn_def[:only_for] == nil,
        do: u
  end

  defp own(c, creature_id) do
    for {_, u} <- state(c.zone).zone_creatures.creatures,
        u.entity.creature_id == creature_id,
        u.spawn_def[:only_for] == c.guid,
        do: u
  end

  defp runners(c), do: Enum.flat_map(@captives, &own(c, &1))

  defp near?(unit, at, range), do: Context.distance(unit.entity.position, at) <= range

  defp quest(id), do: Enum.find(MemoryStore.load(id), &(&1.id == @quest))
  defp objectives(id), do: quest(id).objectives

  defp hidden?(c, unit) do
    info = state(c.zone).player_info[c.guid]

    Enum.any?(
      [:script_hidden, :hidden_units, :gated_units],
      &MapSet.member?(info[&1] || MapSet.new(), unit)
    )
  end

  defp open(c), do: script_state(c.zone, map_script(c)).open

  defp map_script(c) do
    [%{name: name} | _] = Enum.filter(script_list(c.zone), &(&1.name =~ "LeaveNoManBehind"))
    name
  end

  defp zone_pid({world, instance}), do: GenServer.whereis(Instance.via_tuple(world, instance))
  defp state(zone), do: :sys.get_state(zone_pid(zone), @patience)
end
