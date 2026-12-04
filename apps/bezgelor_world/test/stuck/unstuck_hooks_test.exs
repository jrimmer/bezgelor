defmodule BezgelorWorld.Zone.UnstuckHooksTest do
  @moduledoc """
  The Stuck window's resurrect in the zone (`BezgelorWorld.Zone.UnstuckHooks`): which casts the
  fight rule applies to, the refusal and its chat line, and the casts it can cancel.
  """
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorWorld.Spell.Caster
  alias BezgelorWorld.Zone.UnstuckHooks

  @open_world 426
  @free 52_577
  @paid 53_455

  defp state(overrides \\ %{}) do
    guid = EntityId.player(7)

    Map.merge(
      %{
        zone_id: @open_world,
        entities: %{guid => %Entity{guid: guid, type: :player, position: {1.0, 2.0, 3.0}}},
        player_info: %{
          guid => %{
            character: %{id: 7},
            connection: self(),
            ghost: nil,
            caster: %Caster{cooldowns: %{@free => 123}}
          }
        },
        players_in_combat: MapSet.new()
      },
      overrides
    )
  end

  defp guid, do: EntityId.player(7)

  describe "gate/3" do
    test "the free spell, its paid variant and a request that names either are one rule" do
      fighting = state(%{players_in_combat: MapSet.new([guid()])})

      for request <- [
            %{spell4_id: @free},
            %{spell4_id: @paid},
            %{spell4_id: @free, on_cooldown_spell4_id: @paid}
          ] do
        assert {:error, :combat} = UnstuckHooks.gate(fighting, guid(), request)
        assert :ok = UnstuckHooks.gate(state(), guid(), request)
      end
    end

    test "any other cast is not touched" do
      fighting = state(%{players_in_combat: MapSet.new([guid()])})
      assert :ok = UnstuckHooks.gate(fighting, guid(), %{spell4_id: 49_881})
      assert :ok = UnstuckHooks.gate(fighting, guid(), %{spell4_base_id: 38_017})
    end

    test "a dead player, and in an instance a fight anywhere, are refused" do
      dead = put_in(state().player_info[guid()].ghost, %{guid: 1})
      assert {:error, :dead} = UnstuckHooks.gate(dead, guid(), %{spell4_id: @free})

      other_fighting = MapSet.new([EntityId.player(1)])

      assert {:error, :encounter} =
               UnstuckHooks.gate(
                 state(%{zone_id: 382, players_in_combat: other_fighting}),
                 guid(),
                 %{spell4_id: @free}
               )

      assert :ok =
               UnstuckHooks.gate(state(%{players_in_combat: other_fighting}), guid(), %{
                 spell4_id: @free
               })
    end
  end

  describe "refused/4" do
    test "tells the player why" do
      UnstuckHooks.refused(state(), guid(), :combat)
      assert_receive {:"$gen_cast", {:send_packet, :server_chat, _}}
    end

    test "a refusal at landing gives back the free spell's cooldown; one at the start has none to give back" do
      assert %{player_info: %{} = info} = UnstuckHooks.refused(state(), guid(), :combat)
      assert info[guid()].caster.cooldowns == %{@free => 123}

      assert %{player_info: %{} = info} =
               UnstuckHooks.refused(state(), guid(), :combat, landed: true)

      assert info[guid()].caster.cooldowns == %{}
    end
  end

  describe "pending/1" do
    test "lists the unstuck casts a caster has under way, and nothing else" do
      caster = %Caster{
        pending: %{
          1 => %{spell4: %{id: @free}},
          2 => %{spell4: %{id: 49_881}},
          3 => %{spell4: %{id: @paid}}
        }
      }

      assert Enum.sort(UnstuckHooks.pending(caster)) == [1, 3]
      assert UnstuckHooks.pending(%Caster{}) == []
    end
  end
end
