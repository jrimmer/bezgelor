defmodule BezgelorWorld.Zone.ArrivalGraceTest do
  @moduledoc """
  A player whose client has only just loaded starts no proximity event and is picked by no
  creature for a moment (`BezgelorWorld.Zone.Arrival`): Megatech Station, "The Last
  Resistance" (public event 142), and its anchor.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Zone.CreatureCombat

  @grace 3_000

  setup do
    Application.put_env(:bezgelor_world, :arrival_grace_ms, @grace)
    on_exit(fn -> Application.put_env(:bezgelor_world, :arrival_grace_ms, 0) end)
    # The event alone, with its own anchor, on a world without static spawns; its Warbot
    # (the static unit a proximity start asks for) is left out.
    d = %{Definitions.get(142) | units: []}
    {:ok, zone: start_zone(public_events: [d]), anchor: d.anchor}
  end

  defp started?(zone), do: Map.has_key?(public_events(zone) || %{}, 142)

  test "the event does not start while the player's client is arriving, and does afterwards", %{zone: zone, anchor: anchor} do
    enter(zone, connection(), position: anchor, health: 100_000, character: [arriving: true])

    Process.sleep(2_000)
    refute started?(zone)
    assert eventually(fn -> started?(zone) end, 5_000)
  end

  test "an in-world teleport to the station waits the same way", %{zone: zone, anchor: {x, y, z} = anchor} do
    guid = enter(zone, connection(), position: {x + 1_000.0, y, z}, health: 100_000)
    Instance.player_relocated(zone, guid, anchor, {0.0, 0.0, 0.0})

    Process.sleep(2_000)
    refute started?(zone)
    assert eventually(fn -> started?(zone) end, 5_000)
  end

  test "no creature picks an arriving player" do
    creature = %{
      entity: %BezgelorCore.Entity{guid: 1, type: :creature, faction: 281, level: 5, health: 100, creature_id: 31895},
      ai: %{state: :idle},
      script_flags: %{aggressive: true}
    }

    player = %{position: {1.0, 0.0, 0.0}, hit_radius: 1.0, faction: 166, alive?: true, level: 5, world_id: 0}

    assert CreatureCombat.aggro_target(creature, %{7 => player}, {0.0, 0.0, 0.0}) == 7
    assert CreatureCombat.aggro_target(creature, %{7 => Map.put(player, :arriving?, true)}, {0.0, 0.0, 0.0}) == nil
  end
end
