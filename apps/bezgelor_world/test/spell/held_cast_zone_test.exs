defmodule BezgelorWorld.Spell.HeldCastZoneTest do
  @moduledoc """
  A held ability key through a zone. The client sends ClientCastSpellContinuous once
  when the key goes down and once when it comes up; the zone repeats the press in
  between (`Zone.Instance`, `:held_cast`), so the ability is cast again as soon as it
  can be. A tap casts once.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorData.Store
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Zone.Instance

  # Relentless Strikes (RapidTap: each press is the next tap, a global cooldown apart).
  @relentless_strikes 18_309
  # Kick (an instant with a 20 s cooldown).
  @kick 38_017
  # [PMOUNT] Summon Spell - Ground Mount - Equivar: 1.5 s cast.
  @equivar 2823

  setup do
    {zone, _world_id} = start_zone()
    guid = enter_player(zone, 81, class: 1, level: 10)
    collect(300)
    {:ok, zone: zone, guid: guid}
  end

  @request %{spell4_base_id: @relentless_strikes, tier: 1, target_id: 0, client_cast_id: 0}

  # The key goes down (a ClientCastSpellContinuous press, `CastSpellHandler`).
  defp key_down(zone, guid), do: Instance.cast_spell(zone, guid, Map.put(@request, :hold, true))
  defp key_up(zone, guid), do: Instance.release_spell(zone, guid, @relentless_strikes)

  defp starts(packets), do: Enum.count(packets, &match?({:server_spell_start, _}, &1))

  # The Spell4Bases of the casts started (ServerSpellStart: uint32 unique id, then the
  # Spell4 id in 18 bits).
  defp started_bases(packets) do
    for {:server_spell_start, data} <- packets do
      {:ok, _id, reader} = PacketReader.read_uint32(PacketReader.new(data))
      {:ok, spell4_id, _reader} = PacketReader.read_bits(reader, 18)
      with {:ok, spell4} <- Store.get(:spells, spell4_id), do: Map.get(spell4, :base_spell_id)
    end
  end

  defp held(zone, guid), do: get_in(zone_state(zone).player_info, [guid, :held_cast])
  defp held_bases(zone, guid), do: Enum.map((held(zone, guid) || %{keys: []}).keys, & &1.spell4_base_id)
  defp refusals(packets), do: Enum.count(packets, &match?({:server_spell_cast_result, _}, &1))

  # The ServerSpellStart count of one press (the spell and the spell it proxies).
  defp one_press(zone, guid) do
    Instance.cast_spell(zone, guid, @request)
    n = starts(collect(2_500))
    assert n > 0
    n
  end

  test "a tap casts once", %{zone: zone, guid: guid} do
    one = one_press(zone, guid)

    key_down(zone, guid)
    Process.sleep(60)
    key_up(zone, guid)

    packets = collect(2_500)
    assert starts(packets) == one
    assert refusals(packets) == 0
  end

  test "a held key casts again and again until it is released", %{zone: zone, guid: guid} do
    one = one_press(zone, guid)

    key_down(zone, guid)
    held = collect(3_000)
    assert starts(held) >= 3 * one
    assert refusals(held) == 0

    key_up(zone, guid)
    # Whatever was already under way ends; nothing new starts after the release.
    collect(300)
    assert starts(collect(2_000)) == 0
  end

  # The client keeps a list of held keys (0x1403bd3d0) and sends each one's press and release.
  test "a second held key repeats until its release, then the first goes on", %{zone: zone, guid: guid} do
    one_press(zone, guid)

    key_down(zone, guid)
    collect(600)
    Instance.cast_spell(zone, guid, %{@request | spell4_base_id: @kick} |> Map.put(:hold, true))

    # Kick casts once; its repeats meet its cooldown and say nothing; Relentless Strikes waits.
    packets = collect(1_500)
    assert @kick in started_bases(packets)
    assert refusals(packets) == 0
    refute @relentless_strikes in started_bases(packets)
    assert held_bases(zone, guid) == [@kick, @relentless_strikes]

    # Kick's key comes up while Relentless Strikes' is still down: it goes on.
    Instance.release_spell(zone, guid, @kick)
    assert @relentless_strikes in started_bases(collect(2_000))
    assert held_bases(zone, guid) == [@relentless_strikes]

    key_up(zone, guid)
    assert held(zone, guid) == nil
    collect(300)
    assert starts(collect(1_500)) == 0
  end

  test "turning the hold option off lets go of the key", %{zone: zone, guid: guid} do
    one_press(zone, guid)

    key_down(zone, guid)
    assert starts(collect(1_500)) > 0

    # ClientOptions turning a casting option the hold needs off: the client sends no release.
    Instance.end_held_casts(zone, guid)
    assert held(zone, guid) == nil
    collect(300)
    assert starts(collect(2_000)) == 0
  end

  test "a held key waits for the mount's cast and ends when the player rides", %{zone: zone, guid: guid} do
    one_press(zone, guid)

    key_down(zone, guid)
    collect(400)
    # The mount's button (ClientCastSpell): its 1.5 s cast is not cut short by the repeats.
    Instance.cast_spell(zone, guid, %{spell4_id: @equivar, target_id: 0, client_cast_id: 7})

    eventually(fn -> get_in(zone_state(zone).player_info, [guid, :mount]) end, 4_000, "not mounted")
    collect(300)
    assert held(zone, guid) == nil
    # Nothing is cast from the saddle, and the player stays mounted.
    assert starts(collect(1_500)) == 0
    assert get_in(zone_state(zone).player_info, [guid, :mount])
  end
end
