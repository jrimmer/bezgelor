defmodule BezgelorProtocol.ClientOracle.CreatureCombatPacketsTest do
  @moduledoc """
  Combat state packets (creatures fighting back, player health), checked
  against the client's parser: each is accepted whole and rejected when cut
  short.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle

  alias BezgelorProtocol.Packets.World.{
    ServerEntityAggroSwitch,
    ServerEntityPropertiesUpdate,
    ServerEntityStandState,
    ServerEntityStatUpdateInteger,
    ServerEntityTargetUnit,
    ServerEntityThreatListUpdate,
    ServerPlayerHealthUpdate,
    ServerUnitEnteredCombat
  }

  @player 0x2000_0001
  @mob 0x4000_0123

  defp check(opcode, module, packet) do
    payload = ClientOracle.encode(module, packet)
    assert :ok = ClientOracle.accepts?(opcode, payload)

    assert {:error, _} =
             ClientOracle.accepts?(opcode, binary_part(payload, 0, byte_size(payload) - 1))

    payload
  end

  test "ServerUnitEnteredCombat, in and out" do
    for in_combat <- [true, false] do
      payload =
        check(:server_unit_entered_combat, ServerUnitEnteredCombat, %ServerUnitEnteredCombat{
          unit_id: @mob,
          in_combat: in_combat
        })

      assert byte_size(payload) == 5
    end
  end

  test "combat stance: ServerEntityStandState and Sheathed" do
    for stand_state <- [ServerEntityStandState.stand(), ServerEntityStandState.state0()] do
      payload =
        check(:server_entity_stand_state, ServerEntityStandState, %ServerEntityStandState{
          unit_id: @mob,
          stand_state: stand_state
        })

      # 32 + 4 + 14 bits
      assert payload == <<@mob::little-32, stand_state::little-24>>
    end

    for sheathed <- [0, 1] do
      check(
        :server_entity_stat_update_integer,
        ServerEntityStatUpdateInteger,
        %ServerEntityStatUpdateInteger{
          unit_id: @mob,
          stat: ServerEntityStatUpdateInteger.stat_sheathed(),
          value: sheathed
        }
      )
    end
  end

  test "ServerEntityTargetUnit" do
    payload =
      check(:server_entity_target_unit, ServerEntityTargetUnit, %ServerEntityTargetUnit{
        unit_id: @mob,
        new_target_id: @player,
        threat_level: 1234
      })

    assert payload == <<@mob::little-32, @player::little-32, 1234::little-32>>
  end

  test "ServerEntityThreatListUpdate: a full list and an empty one" do
    full = for i <- 1..5, do: {@player + i, 10_000 - i}

    for entries <- [full, []] do
      payload =
        check(
          :server_entity_threat_list_update,
          ServerEntityThreatListUpdate,
          %ServerEntityThreatListUpdate{
            unit_id: @mob,
            entries: entries
          }
        )

      assert byte_size(payload) == 44
    end
  end

  test "ServerEntityAggroSwitch" do
    payload =
      check(:server_entity_aggro_switch, ServerEntityAggroSwitch, %ServerEntityAggroSwitch{
        unit_id: @mob,
        target_id: @player
      })

    assert payload == <<@mob::little-32, @player::little-32>>
  end

  test "ServerPlayerHealthUpdate" do
    payload =
      check(:server_player_health_update, ServerPlayerHealthUpdate, %ServerPlayerHealthUpdate{
        unit_id: @player,
        health: 512,
        mask: 0
      })

    # 32 + 32 + 18 bits
    assert byte_size(payload) == 11
  end

  test "ServerEntityPropertiesUpdate with several properties" do
    packet = %ServerEntityPropertiesUpdate{
      unit_id: @player,
      properties: [{7, 600.0, 600.0}, {35, 54.0, 219.0}, {42, 10.0, 120.0}]
    }

    payload = check(:server_entity_properties_update, ServerEntityPropertiesUpdate, packet)
    # 32 + 8 + 3 x (8 + 32 + 32) bits
    assert byte_size(payload) == div(32 + 8 + 3 * 72 + 7, 8)

    # The client's struct holds the unit id and the count (3); the entries are
    # in a separate list.
    {:ok, %{struct: struct}} = ClientOracle.unpack(:server_entity_properties_update, payload)
    assert String.starts_with?(struct, "0100002003")
  end
end
