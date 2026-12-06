defmodule BezgelorWorld.TalkingHeadsZoneTest do
  @moduledoc """
  The communicator talking heads in real instances (`BezgelorWorld.TalkingHeads`,
  `BezgelorWorld.Scripts.TalkingHeads`, `talking_heads.json`): Ruins of Kel Voreth's briefing
  to an arriving player (the Exile line to an Exile, never the Dominion one), Protogames
  Academy's Phineas A. Rotostar when a boss falls, and the Ultimate Protogames announcer's
  death commentary. Every packet is checked by the client oracle when it is available.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorCore.AI
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.TalkingHeads

  @kel_voreth 1336
  @protogames_academy 3173
  @ultimate_protogames 2980
  @redmoon_terror 3032

  defp start(world_id, extra \\ []) do
    start_zone(
      world_id: world_id,
      instance_id: 810_000 + System.unique_integer([:positive]),
      instance: %{kind: :dungeon, difficulty: 0, owner: {:solo, 1}},
      scripts: [
        {:map, [world_id], BezgelorWorld.Scripts.TalkingHeads,
         %{slug: {:talking_heads, world_id}, world_id: world_id}}
        | extra
      ]
    )
  end

  # ServerCommunicatorMessage: the row id (15 bits) and CheckConditions (1 bit).
  defp message_id(payload) do
    {:ok, id, r} = PacketReader.read_bits(PacketReader.new(payload), 15)
    {:ok, check, _} = PacketReader.read_bits(r, 1)
    {id, check}
  end

  defp messages(packets),
    do: for({:server_communicator_message, data} <- packets, do: message_id(data))

  test "the data names the six instances, and each trigger plays rows the client starts" do
    worlds = TalkingHeads.worlds()

    for w <- [@kel_voreth, @protogames_academy, @ultimate_protogames, 382, 1263, @redmoon_terror],
        do: assert(w in worlds)

    for t <- TalkingHeads.triggers(), t["provenance"] in ["derived", "guess"] do
      assert is_binary(t["basis"]) and t["basis"] != ""
      assert TalkingHeads.resolve(TalkingHeads.spec(t), &hd/1) != []
    end
  end

  test "Kel Voreth: an arriving Exile hears Avra Darkos's briefing (3953), not Toric Antevian's (3940), once" do
    zone = start(@kel_voreth)

    enter(zone, connection(),
      position: {195.0, -899.0, 225.0},
      character: [level: 20, faction_id: 167]
    )

    lines = messages(collect_packets(1_500))
    assert {3953, 0} in lines
    refute Enum.any?(lines, &match?({3940, _}, &1))
  end

  test "Protogames Academy: Phineas comments when Invulnotron falls (7438)" do
    zone = start(@protogames_academy)

    player =
      enter(zone, connection(), position: {-24_330.0, -974.0, -28_917.0}, character: [level: 10])

    collect_packets(500)

    {:ok, guid} = Instance.spawn_creature(zone, 1, {-24_335.0, -974.0, -28_917.0})

    :ok =
      Instance.update_creature(zone, guid, fn c ->
        %{
          c
          | entity: %{c.entity | creature_id: 67_475, level: 10},
            ai: AI.new(c.entity.position, wander_enabled: false)
        }
      end)

    damage(zone, guid, player, 10_000_000)
    lines = messages(collect_packets(1_500))
    assert {7438, 0} in lines
  end

  test "Redmoon Terror: the Robomination's objective plays Ish'amel's line (8108) once, for the client to check" do
    trigger =
      Enum.find(
        TalkingHeads.for_world(@redmoon_terror),
        &(&1["on"] == "objective" and &1["objective_id"] == 4549)
      )

    assert %{"status" => "active", "provenance" => "derived", "play" => %{"messages" => [8108]}} =
             trigger

    zone = start(@redmoon_terror)
    enter(zone, connection(), position: {0.0, 0.0, 0.0}, character: [level: 50])
    collect_packets(500)

    # The objective turns active, then reports itself active again with progress: one line, not two.
    trigger(zone, "TalkingHeads", :on_public_event_objective, [705, 4549, :active, 0])
    trigger(zone, "TalkingHeads", :on_public_event_objective, [705, 4549, :active, 1])

    # Its prerequisite (43750: objective 4549 active) is not a faction's, so the client checks it.
    assert [{8108, 1}] = messages(collect_packets(1_500))
  end

  test "Ultimate Protogames: a contestant's death gets the announcer's commentary (ServerStoryTextCommunicator)" do
    zone = start(@ultimate_protogames)
    player = enter(zone, connection(), position: {0.0, 0.0, 0.0}, character: [level: 50])
    collect_packets(300)

    assert {:ok, :killed} = Instance.death_admin(zone, player, :kill)
    line = await_packet(:server_story_text_communicator)

    {:ok, text_id, r} = PacketReader.read_bits(PacketReader.new(line), 32)
    {:ok, _random, r} = PacketReader.read_bits(r, 32)
    {:ok, 0, r} = PacketReader.read_bits(r, 8)
    {:ok, creature_id, _} = PacketReader.read_bits(r, 18)

    assert text_id in 656_103..656_110
    assert creature_id == 65_788
  end
end
