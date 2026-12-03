defmodule BezgelorWorld.Spell.CastEndViewersZoneTest do
  @moduledoc """
  A cast that ends early ends for everyone who saw it start (bez-s052).

  Production reports 29 and 35: an Electrocute cut short kept playing on other players'
  screens, and a Medic ran by with raised hands, casting nothing. Every pending cast is
  announced to the other players (ServerSpellStart), but an early end (cancelled by moving,
  stopped by the client, interrupted, the caster dead) told only the caster. Now the others
  get ServerSpellInterrupted1 naming the caster, with CastResult CasterMovement (0x22); the
  caster's own packet is unchanged. Packets go to every player in the zone (as the start
  does), so whoever got the start gets the end.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerSpellInterrupted1

  @pos {1000.0, 10.0, 1000.0}
  @near {1004.0, 10.0, 1000.0}
  @discharge 38_201
  @pulse 58_832
  # Meditate's channel (propertyFlags 0x200, Stationary): Discharge is Mobile (#462).
  @meditate 32_818

  @moduletag timeout: 120_000

  setup do
    {zone, _world_id} = start_zone(977_000)
    {:ok, zone: zone}
  end

  defp pulse_cast(zone, guid, spell4_id \\ @pulse) do
    {id, cast} =
      Enum.find(zone_state(zone).player_info[guid].caster.pending, fn {_id, cast} ->
        cast.spell4.id == spell4_id
      end)

    {id, cast.started_at}
  end

  # Everything sent in `ms`, with who it went to: [{connection id, opcode, data}].
  defp collect_all(ms) do
    deadline = System.monotonic_time(:millisecond) + ms
    collect_all_loop(deadline, [])
  end

  defp collect_all_loop(deadline, acc) do
    left = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {:sent, who, opcode, data} -> collect_all_loop(deadline, [{who, opcode, data} | acc])
    after
      left -> Enum.reverse(acc)
    end
  end

  defp cast_id(data), do: data |> PacketReader.new() |> PacketReader.read_uint32() |> elem(1)

  defp sent(packets, who, opcode, id),
    do: for({^who, ^opcode, data} <- packets, cast_id(data) == id, do: data)

  defp encode(struct) do
    {:ok, w} = ServerSpellInterrupted1.write(struct, PacketWriter.new())
    PacketWriter.to_binary(w)
  end

  # The caster's interrupt as before: no caster id.
  defp caster_interrupt(id, result),
    do: encode(%ServerSpellInterrupted1{server_unique_id: id, cast_result: result})

  defp viewer_interrupt(id, caster),
    do:
      encode(%ServerSpellInterrupted1{
        server_unique_id: id,
        cast_result: 0x22,
        caster_unit_id: caster
      })

  test "an Esper's Meditate cancelled by moving ends for the player beside it, once; the caster's packet is unchanged",
       ctx do
    caster = enter_player(ctx.zone, 21, class: 3, position: @pos, health: 100_000)
    _viewer = enter_player(ctx.zone, 22, class: 1, position: @near, health: 100_000)
    {x, y, z} = @pos
    flush_sent()

    cast(ctx.zone, caster, {:spell4, @meditate}, caster, 1)
    {id, started} = pulse_cast(ctx.zone, caster, @meditate)

    # Past the 1000 ms grace, before the second pulse (2000 ms): 3 m is past the drift.
    Process.sleep(max(started + 1_050 - System.monotonic_time(:millisecond), 0))
    move(ctx.zone, caster, {x + 3.0, y, z})

    packets = collect_all(1_000)

    # The viewer saw it start, and is told it ended, naming the caster.
    assert sent(packets, 22, :server_spell_start, id) != []
    assert sent(packets, 22, :server_spell_interrupted1, id) == [viewer_interrupt(id, caster)]
    assert sent(packets, 22, :server_spell_finish, id) == []

    # The caster gets exactly what it got before: one CasterMovement interrupt, no caster id.
    assert sent(packets, 21, :server_spell_interrupted1, id) == [caster_interrupt(id, 0x22)]
  end

  test "a cast the caster stops (ClientSpellStopCast) ends for the viewer too", ctx do
    caster = enter_player(ctx.zone, 23, class: 4, position: @pos, health: 100_000)
    _viewer = enter_player(ctx.zone, 24, class: 1, position: @near, health: 100_000)
    flush_sent()

    cast(ctx.zone, caster, @discharge, caster, 1)
    {id, _started} = pulse_cast(ctx.zone, caster)
    BezgelorWorld.Zone.Instance.stop_cast(ctx.zone, caster, id)

    packets = collect_all(800)
    assert sent(packets, 24, :server_spell_interrupted1, id) == [viewer_interrupt(id, caster)]
    assert sent(packets, 23, :server_spell_interrupted1, id) == [caster_interrupt(id, 0x06)]
  end

  test "a cast that runs to its end sends the viewer its finish and no interrupt", ctx do
    caster = enter_player(ctx.zone, 25, class: 4, position: @pos, health: 100_000)
    _viewer = enter_player(ctx.zone, 26, class: 1, position: @near, health: 100_000)
    flush_sent()

    cast(ctx.zone, caster, @discharge, caster, 1)
    {id, _started} = pulse_cast(ctx.zone, caster)

    packets = collect_all(1_800)
    assert sent(packets, 26, :server_spell_interrupted1, id) == []
    assert sent(packets, 25, :server_spell_interrupted1, id) == []
    assert length(sent(packets, 26, :server_spell_finish, id)) == 1
  end
end
