defmodule BezgelorWorld.Zone.FloatingActionBarTest do
  @moduledoc """
  The bars of buttons a spell gives the player and the items a spell gives
  (Spell4Effects ActionBarSet 23 and GiveItemToPlayer 43), on the Soldier's Weapon Locker: its
  activation spell (55640) shows the floating bar of ActionBarShortcutSet 474 (the Atom
  Neutralizer Gun, Frag and Stun Grenades, the Aegis 4 Defense System, and a button that takes
  the bar away); a button casts its spell (ClientGameCommand, ShortcutSet 7), which gives the
  weapon. Before, the effects did nothing: no bar, no weapon. Every packet sent to the player
  is checked against the client's parser.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorData.Store
  alias BezgelorProtocol.ClientOracle
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @locker_spell 55_640
  @bar 474
  @gun 37_259
  @pos {1000.0, 10.0, 1000.0}

  setup do
    world_id = 961_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)

    {_account, character} = account_with_character()
    {:ok, zone: {world_id, 1}, character: character}
  end

  defp connection(tag) do
    test = self()

    spawn_link(fn ->
      loop = fn loop ->
        receive do
          {:"$gen_cast", {:send_packet, opcode, data}} ->
            verdict =
              if ClientOracle.available?(), do: ClientOracle.accepts?(opcode, data), else: :ok

            send(test, {:sent, tag, opcode, data, verdict})

          _ ->
            :ok
        end

        loop.(loop)
      end

      loop.(loop)
    end)
  end

  defp enter(zone, conn, character) do
    guid = EntityId.player(character.id)

    player = %Entity{
      guid: guid,
      type: :player,
      name: character.name,
      level: 10,
      position: @pos,
      rotation: {0.5, 0.0, 0.0},
      health: 100,
      max_health: 100
    }

    map = %{
      id: character.id,
      account_id: character.account_id,
      name: character.name,
      race: 1,
      sex: 0,
      class: 1,
      level: 10,
      faction_id: 167
    }

    :ok = Instance.enter(zone, player, map, conn)
    guid
  end

  defp await(tag, match?, timeout) do
    receive do
      {:sent, ^tag, op, data, verdict} ->
        assert verdict == :ok, "#{op} rejected by the client: #{inspect(verdict)}"
        if match?.({op, data}), do: {op, data}, else: await(tag, match?, timeout)
    after
      timeout -> flunk("#{tag}: the expected packet didn't come within #{timeout} ms")
    end
  end

  # ShortcutSet 4 bits (7, FloatingSpellBar), then the set id 14 bits, bit-packed from the low bits.
  defp bar?({:server_show_action_bar, data}, set) do
    <<word::little-32, _::binary>> = data <> <<0, 0, 0, 0>>
    Bitwise.band(word, 0xF) == 7 and Bitwise.band(Bitwise.bsr(word, 4), 0x3FFF) == set
  end

  defp bar?(_, _), do: false

  test "the Weapon Locker's bar holds its weapons; a button gives its weapon" do
    assert Store.action_bar_spell(@bar, 0) == 55_643
    assert Store.action_bar_spell(@bar, 5) == nil
  end

  test "casting the Weapon Locker shows its floating bar, and a button gives the weapon",
       %{zone: zone, character: character} do
    guid = enter(zone, connection(:p), character)

    Instance.cast_spell(zone, guid, %{
      spell4_id: @locker_spell,
      target_id: guid,
      user_initiated: false
    })

    await(:p, &bar?(&1, @bar), 10_000)

    # The first button: the Atom Neutralizer Gun (55643 gives item 37259).
    Instance.floating_bar_cast(zone, guid, 0, 0)
    await(:p, &match?({:server_item_add, _}, &1), 10_000)

    model = BezgelorWorld.Inventory.load(character.id)
    assert BezgelorWorld.Inventory.has_item_count?(model, @gun, 1)

    # The last button (55644) takes the bar away: the bar's set goes to 0.
    Instance.floating_bar_cast(zone, guid, 4, 0)
    await(:p, &bar?(&1, 0), 10_000)
  end

  test "a button with no floating bar does nothing", %{zone: zone, character: character} do
    guid = enter(zone, connection(:p), character)
    Instance.floating_bar_cast(zone, guid, 0, 0)
    refute_receive {:sent, :p, :server_spell_start, _, _}, 1_000
  end
end
