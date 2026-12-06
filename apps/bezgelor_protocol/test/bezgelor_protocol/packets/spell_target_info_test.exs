defmodule BezgelorProtocol.Packets.SpellTargetInfoTest do
  @moduledoc """
  SpellEffectResult and its AdditionalEffectResult (a Multi-Hit) as SpellTargetInfo writes them.
  """
  use ExUnit.Case, async: true

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.SpellTargetInfo

  @damage %{
    raw_damage: 101,
    raw_scaled_damage: 102,
    absorbed_amount: 103,
    shield_absorb_amount: 104,
    adjusted_damage: 105,
    overkill_amount: 106,
    glance_amount: 107,
    killed_target: true,
    combat_result: 2,
    damage_type: 1
  }

  defp written(damage) do
    PacketWriter.new()
    |> SpellTargetInfo.write_effect_result(damage)
    |> PacketWriter.to_binary()
    |> PacketReader.new()
  end

  defp words(r, n) do
    Enum.map_reduce(1..n, r, fn _, r ->
      {:ok, w, r} = PacketReader.read_uint32(r)
      {w, r}
    end)
  end

  defp bits(r, n) do
    {:ok, v, r} = PacketReader.read_bits(r, n)
    {v, r}
  end

  test "a hit without a Multi-Hit: the seven amounts, killed, result, damage type, no additional result" do
    r = written(@damage)
    {amounts, r} = words(r, 7)
    assert amounts == [101, 102, 103, 104, 105, 106, 107]
    {killed, r} = bits(r, 1)
    {result, r} = bits(r, 4)
    {type, r} = bits(r, 3)
    {count, _r} = bits(r, 8)
    assert {killed, result, type, count} == {1, 2, 1, 0}
  end

  # The client's CombatLogMultiHit made from it takes raw damage from word 0, the amount from 1,
  # absorption from 3, shield from 4, glance from 5 and overkill from 6 (WildStar64.exe
  # 0x140563dc0). In the SpellEffectResult's order the landed amount was read as shield.
  test "a Multi-Hit: raw, amount, overheal, absorption, shield, glance, overkill, then result 2" do
    multi = %{
      raw_damage: 31,
      raw_scaled_damage: 30,
      adjusted_damage: 25,
      absorbed_amount: 5,
      overkill_amount: 4
    }

    r = written(Map.put(@damage, :multi_hit, multi))
    {_amounts, r} = words(r, 7)
    {_flags, r} = bits(r, 1 + 4 + 3)
    {count, r} = bits(r, 8)
    assert count == 1
    {additional, r} = words(r, 7)
    assert additional == [31, 25, 0, 5, 0, 0, 4]
    {result, _r} = bits(r, 3)
    assert result == 2
  end
end
