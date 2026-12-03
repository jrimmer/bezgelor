defmodule BezgelorWorld.Spell.StationaryCastZoneTest do
  @moduledoc """
  Movement and channels in a zone (#462 and bez-vzd).

  Stationary is Spell4 propertyFlags 0x200, the client's Spell:IsMovingInterrupted after its
  remap (0x1405689b2), not the table's 0x40. Discharge's pulse spell 58832 (0x4000042, 0x40
  without 0x200) is Mobile: it pulses at 410, 820 and 1230 ms whatever the caster does.
  Meditate's channel 32818 (0x10000200) is Stationary, pulsing every 1000 ms from 1000 to
  5000 ms: movement in the first `stationary_cast_grace_ms` (1000) of the cast doesn't
  cancel it, nor does drift within `stationary_cast_drift_m` (1.0 m) of where the player
  stood when the grace ended. Moving further cancels it.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorProtocol.PacketReader

  @pos {1000.0, 10.0, 1000.0}
  @discharge 38_201
  @discharge_pulse 58_832
  @meditate 32_818

  @moduletag timeout: 120_000

  setup do
    {zone, _world_id} = start_zone(976_000)
    {:ok, zone: zone}
  end

  # The channel cast, and when it started (the zone's monotonic clock, the test's own).
  defp channel_cast(zone, guid, spell4_id) do
    {id, cast} =
      Enum.find(zone_state(zone).player_info[guid].caster.pending, fn {_id, cast} ->
        cast.spell4.id == spell4_id
      end)

    {id, cast.started_at}
  end

  defp cast_id(data), do: data |> PacketReader.new() |> PacketReader.read_uint32() |> elem(1)

  defp count(packets, opcode, id),
    do: Enum.count(packets, fn {op, data} -> op == opcode and cast_id(data) == id end)

  test "a Medic running through Discharge gets all three pulses (Mobile)", ctx do
    guid = enter_player(ctx.zone, 1, class: 4, position: @pos, health: 100_000)
    {x, y, z} = @pos
    flush_sent()

    cast(ctx.zone, guid, @discharge, guid, 1)
    {id, _started} = channel_cast(ctx.zone, guid, @discharge_pulse)

    # Running the whole time: 0.7 m a packet, every 100 ms, 8.4 m in all.
    for n <- 1..12 do
      Process.sleep(100)
      move(ctx.zone, guid, {x + n * 0.7, y, z})
    end

    packets = collect(600, 1)
    assert count(packets, :server_spell_interrupted1, id) == 0
    assert count(packets, :server_spell_go, id) == 3
  end

  test "moving 300 ms after pressing Meditate doesn't cancel it, and it pulses all its pulses", ctx do
    guid = enter_player(ctx.zone, 2, class: 3, position: @pos, health: 100_000)
    {x, y, z} = @pos
    flush_sent()

    cast(ctx.zone, guid, {:spell4, @meditate}, guid, 1)
    {id, _started} = channel_cast(ctx.zone, guid, @meditate)

    # Still running when it pressed: 0.7 m a packet, every 100 ms, up to 300 ms in.
    for n <- 1..3 do
      Process.sleep(100)
      move(ctx.zone, guid, {x + n * 0.7, y, z})
    end

    packets = collect(5_400, 2)
    assert count(packets, :server_spell_interrupted1, id) == 0
    assert count(packets, :server_spell_go, id) == 5
  end

  test "after the grace, a 0.5 m drift doesn't cancel Meditate, and a 3 m move does", ctx do
    guid = enter_player(ctx.zone, 3, class: 3, position: @pos, health: 100_000)
    {x, y, z} = @pos
    flush_sent()

    cast(ctx.zone, guid, {:spell4, @meditate}, guid, 1)
    {id, started} = channel_cast(ctx.zone, guid, @meditate)

    # Past the 1000 ms grace, before the second pulse (2000 ms).
    Process.sleep(max(started + 1_100 - System.monotonic_time(:millisecond), 0))
    move(ctx.zone, guid, {x + 0.3, y, z + 0.4})

    packets = collect(1_300, 3)
    assert count(packets, :server_spell_interrupted1, id) == 0
    assert count(packets, :server_spell_go, id) == 2

    move(ctx.zone, guid, {x + 3.0, y, z})
    packets = collect(600, 3)
    assert count(packets, :server_spell_interrupted1, id) == 1
  end
end
