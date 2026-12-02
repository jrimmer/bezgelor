defmodule BezgelorWorld.Combat.StealthStateTest do
  @moduledoc """
  Production reports 61, 62, 119, 128, 140, 150, 155, 235, 292, 295 (bez-1ti6, bez-gmo9): a
  Stalker in stealth is not stealthed for the game: Analyze Weakness (its Stealth prerequisite
  13653) says its prerequisite is missing, and the movement and pose do not change. The client
  sets a unit's stealth state from ServerUnitStealth (0x08F5), which nothing sent.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorWorld.Zone.{Instance, PlayerAuras}

  @moduletag timeout: 120_000

  @pos {1000.0, 10.0, 1000.0}
  # Stealth - Stalker - Base - Offensive - Activate (Spell4).
  @stealth 46073
  @player_id 10

  # [{unit, stealthed?}] of the ServerUnitStealth messages sent to the test's player so far.
  defp stealth_messages(acc \\ []) do
    receive do
      {:sent, @player_id, :server_unit_stealth, <<unit::little-32, _::7, flag::1>>} ->
        stealth_messages([{unit, flag == 1} | acc])

      {:sent, _, _, _} ->
        stealth_messages(acc)
    after
      300 -> Enum.reverse(acc)
    end
  end

  test "entering stealth tells the client, and so does leaving it" do
    packet_log()
    {zone, _world} = start_zone()
    player = enter_player(zone, @player_id, class: 5, level: 15, position: @pos, health: 1_000_000)

    cast(zone, player, {:spell4, @stealth})

    eventually(
      fn -> PlayerAuras.stealthed?(zone_state(zone).player_info[player]) end,
      3_000,
      "stealth never applied"
    )

    assert {player, true} in stealth_messages()

    # An attack breaks it.
    Instance.default_attack(zone, player)

    eventually(
      fn -> not PlayerAuras.stealthed?(zone_state(zone).player_info[player]) end,
      3_000,
      "stealth never ended"
    )

    assert {player, false} in stealth_messages()
  end

  test "a player who arrives later is told of the stealthed one" do
    packet_log()
    {zone, _world} = start_zone()
    stalker = enter_player(zone, @player_id, class: 5, level: 15, position: @pos, health: 1_000_000)

    cast(zone, stalker, {:spell4, @stealth})

    eventually(
      fn -> PlayerAuras.stealthed?(zone_state(zone).player_info[stalker]) end,
      3_000,
      "stealth never applied"
    )

    _ = stealth_messages()

    # The newcomer's connection reports as player 11.
    enter_player(zone, 11, position: {1002.0, 10.0, 1000.0}, health: 1_000)

    assert eventually(
             fn ->
               receive do
                 {:sent, 11, :server_unit_stealth, <<unit::little-32, _::7, 1::1>>} -> unit == stalker
               after
                 200 -> false
               end
             end,
             3_000,
             "the newcomer was not told"
           )
  end
end
