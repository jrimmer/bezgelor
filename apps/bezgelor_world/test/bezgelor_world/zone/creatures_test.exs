defmodule BezgelorWorld.Zone.CreaturesTest do
  @moduledoc """
  A zone's creatures (`Zone.Creatures`), as plain data: spawning, range
  queries, damage, death and respawn. Packets go to the creature's viewers;
  the test process registers itself as one where it checks them.
  """
  # Viewer registry is shared.
  use ExUnit.Case, async: false

  alias BezgelorCore.AI
  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.{ServerEntityDeathState, ServerEntityHealthUpdate}
  alias BezgelorWorld.CreatureViewers
  alias BezgelorWorld.Zone.Creatures

  @world 1

  setup do
    on_exit(fn -> CreatureViewers.remove_all(self()) end)
    :ok
  end

  defp spawned(template_id, position, cs \\ Creatures.new(@world)) do
    {{:ok, guid}, cs} = Creatures.spawn(cs, template_id, position)
    {guid, cs}
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp encoded(%module{} = packet) do
    {:ok, w} = module.write(packet, PacketWriter.new())
    PacketWriter.to_binary(w)
  end

  describe "spawn/3" do
    test "spawns from a template, alive and idle at its spawn point" do
      {guid, cs} = spawned(2, {110.0, 220.0, 330.0})
      creature = Creatures.get(cs, guid, now())

      assert creature.entity.position == {110.0, 220.0, 330.0}
      assert creature.entity.health == creature.template.max_health
      assert creature.spawn_position == {110.0, 220.0, 330.0}
      refute AI.in_combat?(creature.ai)
      assert Creatures.count(cs) == 1
    end

    test "unknown templates" do
      assert {{:error, :template_not_found}, _} =
               Creatures.spawn(Creatures.new(@world), 999, {0.0, 0.0, 0.0})
    end
  end

  describe "in_range/5" do
    test "creatures within range, dead ones only when asked" do
      {a, cs} = spawned(1, {1000.0, 1000.0, 1000.0})
      {b, cs} = spawned(2, {1005.0, 1000.0, 1000.0}, cs)
      {_far, cs} = spawned(3, {1050.0, 1000.0, 1000.0}, cs)

      guids = fn cs, dead? ->
        cs
        |> Creatures.in_range({1000.0, 1000.0, 1000.0}, 10.0, dead?, now())
        |> Enum.map(& &1.entity.guid)
      end

      assert Enum.sort(guids.(cs, false)) == Enum.sort([a, b])

      {{:ok, :killed, _}, cs} = Creatures.damage(cs, a, 12345, 1_000_000, now())
      assert guids.(cs, false) == [b]
      # Player views keep corpses until they respawn.
      assert Enum.sort(guids.(cs, true)) == Enum.sort([a, b])
    end

    # The client animates a whole wander leg from one command; the creature's
    # stored position is the leg's end, but queries see where it is now.
    test "a wandering creature is where it is along its path" do
      start = {7000.0, 0.0, 7000.0}
      finish = {7040.0, 0.0, 7000.0}
      {guid, cs} = spawned(1, start)
      t = now()

      cs =
        Creatures.update(cs, guid, fn c ->
          %{
            c
            | ai: AI.start_wander(c.ai, [start, finish], 20_000, t - 10_000),
              entity: %{c.entity | position: finish}
          }
        end)

      in_range =
        &Enum.map(Creatures.in_range(cs, &1, 3.0, false, now()), fn c -> c.entity.guid end)

      assert guid in in_range.({7020.0, 0.0, 7000.0})
      refute guid in in_range.(finish)

      {x, _, _} = Creatures.get(cs, guid, now()).entity.position
      assert_in_delta x, 7020.0, 1.0
    end
  end

  describe "damage/5" do
    test "takes health, tells the viewers, adds threat and enters combat" do
      {guid, cs} = spawned(1, {6000.0, 6000.0, 6000.0})
      CreatureViewers.add(guid, self())
      max = Creatures.get(cs, guid, now()).entity.max_health

      assert {{:ok, :damaged, %{remaining_health: health}}, cs} =
               Creatures.damage(cs, guid, 0x2000_0001, 10, now())

      assert health == max - 10
      expected = encoded(%ServerEntityHealthUpdate{unit_id: guid, health: health})
      assert_receive {:"$gen_cast", {:send_packet, :server_entity_health_update, ^expected}}

      ai = Creatures.get(cs, guid, now()).ai
      assert AI.in_combat?(ai)
      assert AI.highest_threat_target(ai) == 0x2000_0001
    end

    test "threat follows damage across attackers" do
      {guid, cs} = spawned(2, {8300.0, 8000.0, 8000.0})
      {_, cs} = Creatures.damage(cs, guid, 1, 5, now())
      {_, cs} = Creatures.damage(cs, guid, 2, 10, now())
      {{:ok, :damaged, info}, cs} = Creatures.damage(cs, guid, 3, 120, now())

      assert Enum.sort(info.participants) == [1, 2, 3]
      assert AI.highest_threat_target(Creatures.get(cs, guid, now()).ai) == 3
    end

    test "the hit that pulls it counts in full" do
      # Before, entering combat replaced the pull's threat with 100: a 140 opener counted as
      # 100. (Template 2 has 150 health: both hits leave it alive, a dead creature has no
      # threat table.)
      {guid, cs} = spawned(2, {8400.0, 8000.0, 8000.0})
      assert Creatures.get(cs, guid, now()).entity.max_health > 145
      {{:ok, :damaged, _}, cs} = Creatures.damage(cs, guid, 1, 140, now())
      {{:ok, :damaged, _}, cs} = Creatures.damage(cs, guid, 2, 5, now())

      ai = Creatures.get(cs, guid, now()).ai
      assert ai.threat_table == %{1 => 140, 2 => 5}
      assert AI.highest_threat_target(ai) == 1
    end

    test "a killing blow: death state, dead AI, no more damage, then respawn" do
      {guid, cs} = spawned(1, {6100.0, 6000.0, 6000.0})
      CreatureViewers.add(guid, self())

      assert {{:ok, :killed, %{remaining_health: 0}}, cs} =
               Creatures.damage(cs, guid, 0x2000_0001, 1_000_000, now())

      dead = encoded(%ServerEntityDeathState{unit_id: guid, dead: true, rez_health: 0})
      assert_receive {:"$gen_cast", {:send_packet, :server_entity_death_state, ^dead}}
      refute Creatures.targetable?(cs, guid)
      assert AI.dead?(Creatures.get(cs, guid, now()).ai)
      assert {{:error, :creature_dead}, ^cs} = Creatures.damage(cs, guid, 0x2000_0001, 1, now())

      # Its respawn timer is a message to the owner (the zone instance).
      assert_receive {:respawn_creature, ^guid}, 15_000
      cs = Creatures.respawn(cs, guid)
      max = Creatures.get(cs, guid, now()).entity.max_health
      alive = encoded(%ServerEntityDeathState{unit_id: guid, dead: false, rez_health: max})
      assert_receive {:"$gen_cast", {:send_packet, :server_entity_death_state, ^alive}}
      assert Creatures.targetable?(cs, guid)
      assert Creatures.get(cs, guid, now()).entity.health == max
    end

    test "overkill leaves 0 health, zero damage changes nothing but threat" do
      {guid, cs} = spawned(1, {8000.0, 8000.0, 8000.0})
      {{:ok, :damaged, %{remaining_health: full}}, cs} = Creatures.damage(cs, guid, 1, 0, now())
      assert full == Creatures.get(cs, guid, now()).entity.max_health
      {{:ok, :killed, %{remaining_health: 0}}, _} = Creatures.damage(cs, guid, 1, 999_999, now())
    end

    test "unknown creatures" do
      assert {{:error, :creature_not_found}, _} =
               Creatures.damage(Creatures.new(@world), 0x4FFF_FFFF, 1, 1, now())
    end
  end

  describe "enter_combat/4" do
    test "puts a live creature in combat, not a dead one" do
      {guid, cs} = spawned(2, {4000.0, 4000.0, 4000.0})
      assert AI.in_combat?(Creatures.enter_combat(cs, guid, 12345, now()).creatures[guid].ai)

      {_, cs} = Creatures.damage(cs, guid, 1, 1_000_000, now())
      refute AI.in_combat?(Creatures.enter_combat(cs, guid, 12345, now()).creatures[guid].ai)
    end
  end

  describe "load_spawns/1" do
    # A restarted zone instance must not duplicate every creature.
    test "loads a world's static spawns once" do
      {count, cs} = Creatures.load_spawns(Creatures.new(3404))
      assert count > 0
      assert Creatures.count(cs) == count
      assert {0, ^cs} = Creatures.load_spawns(cs)
    end
  end

  describe "respawn time scale (BezgelorCore.TimeScale)" do
    # A killing blow on template 1, which has no spawn timer of its own: its template respawn time
    # is the delay. The timer's remaining time is read back from the creature's record.
    defp killed do
      delay = BezgelorCore.CreatureTemplate.get(1).respawn_time
      {guid, cs} = spawned(1, {6300.0, 6000.0, 6000.0})
      {{:ok, :killed, _}, cs} = Creatures.damage(cs, guid, 0x2000_0001, 1_000_000, now())
      {guid, Creatures.get(cs, guid, now()).respawn_timer, delay}
    end

    setup do
      on_exit(fn -> BezgelorCore.TimeScale.put_factor!(1) end)
      :ok
    end

    test "off: the respawn timer runs for the full delay" do
      {_guid, timer, delay} = killed()
      remaining = Process.read_timer(timer)
      assert remaining <= delay and remaining > delay - 1_000
      Process.cancel_timer(timer)
    end

    test "on (factor 10): the respawn timer runs for a tenth of the delay, and the creature respawns then" do
      BezgelorCore.TimeScale.put_factor!(10)
      {guid, timer, delay} = killed()
      remaining = Process.read_timer(timer)
      assert remaining <= div(delay, 10) and remaining > div(delay, 10) - 1_000
      assert_receive {:respawn_creature, ^guid}, div(delay, 10) + 1_000
    end

    test "on: the corpse goes before the scaled respawn, as before" do
      BezgelorCore.TimeScale.put_factor!(10)
      {guid, timer, delay} = killed()
      # min(30 s, half the respawn) unscaled; min(3 s, half the scaled respawn) on.
      assert_receive {:despawn_corpse, ^guid}, div(delay, 20) + 1_000
      Process.cancel_timer(timer)
    end

    test "a harvest node's respawn is scaled the same way" do
      assert BezgelorWorld.Path.Settler.node_respawn_ms() == 60_000
      BezgelorCore.TimeScale.put_factor!(10)
      assert BezgelorWorld.Path.Settler.node_respawn_ms() == 6_000
    end
  end
end
