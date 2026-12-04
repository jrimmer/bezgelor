defmodule BezgelorWorld.Zone.LevianBayGateTest do
  @moduledoc """
  Production reports 304, 532 and 739 (Levian Bay, level 5-6 Dominion, "A Daring Escape" 5866):
  "After warbot is destroyed, gate does not open", "The gate to get to the exile ship will not open
  and cannot leave zone". The gate is Creature2 26859 "Q5866 - Gate - Levian Bay - ACT III", a
  Platform unit on the gate's map prop (ActivePropId 1156734) in the captured world data, and the
  zone never spawned it, so the client kept the map's prop, shut.

  Its Creature2 row puts AP_State1_Idle (1120) first in its animation priority with no
  prerequisite, and the gate model (PRP_Fence_ProtostarSpaceGeneric_009.m3) has Default_Stand and
  AP_State0_Idle on its first frames and AP_State1_Idle after the 1.6 s AP_State0_State1: the unit
  is the gate open. It is spawned now and shown once the player has destroyed the Exile Warbot
  (`BezgelorWorld.Zone.VisibilityGates`, prerequisite 19516: 5866 completed, its objective 1
  active, or achieved).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.{MemoryStore, QuestLog}
  alias BezgelorWorld.Why.Hidden
  alias BezgelorWorld.Zone.VisibilityGates

  @gate 26_859
  @gate_at {-2508.297, -958.9884, -4924.536}
  @gate_prop 1_156_734
  @platform 11
  @a_daring_escape 5866
  @past_the_warbot 19_516
  # Between the Exile Warbot (-2434 -972 -4912) and the gate, on the players' side.
  @before_the_gate {-2495.0, -959.5, -4924.0}

  describe "the gate's quest gate" do
    test "the gate is shut until the Exile Warbot is destroyed" do
      assert VisibilityGates.gate(@gate) == @past_the_warbot

      refute VisibilityGates.shown?(@past_the_warbot, QuestLog.new())

      {:ok, accepted, _} = QuestLog.force_accept(QuestLog.new(), @a_daring_escape)
      refute VisibilityGates.shown?(@past_the_warbot, accepted)

      # Objective 0 (Defeat the Exile Warbot) done: objective 1 (Use the Navigation Controls) is on.
      past_warbot = progress(accepted, [1, 0])
      assert VisibilityGates.shown?(@past_the_warbot, past_warbot)

      {:ok, achieved, _} = QuestLog.achieve(accepted, @a_daring_escape)
      assert VisibilityGates.shown?(@past_the_warbot, achieved)

      completed = QuestLog.new([%{id: @a_daring_escape, state: 3, objectives: []}])
      assert VisibilityGates.shown?(@past_the_warbot, completed)
    end

    test "/c why says the gate stays shut and what opens it" do
      {:ok, accepted, _} = QuestLog.force_accept(QuestLog.new(), @a_daring_escape)
      text = Hidden.sentence(@gate, "Gate", accepted)
      assert text =~ "The Gate stays shut for you until"
      assert Hidden.sentence(@gate, "Gate", progress(accepted, [1, 0])) == nil
    end
  end

  describe "in Levian Bay" do
    setup do
      id = 72_800 + System.unique_integer([:positive])
      MemoryStore.reset(id)
      on_exit(fn -> MemoryStore.reset(id) end)
      zone = start_zone(world_id: 1387, instance_id: 831_000 + System.unique_integer([:positive]))
      {:ok, id: id, zone: zone}
    end

    test "the gate unit stands on the gate's map prop", %{zone: zone} do
      assert [gate] = creatures_of(zone, @gate, @gate_at, 0.5)
      assert gate.spawn_def.entity_type == @platform
      assert gate.spawn_def.active_prop_id == @gate_prop
      # Where the map's prop stands, not lowered onto the terrain; no AI.
      assert gate.spawn_def.keep_height == true
      assert gate.spawn_def.plain == true
    end

    test "its create packet is a Platform on the map prop, with no StandState", %{zone: zone} do
      [gate] = creatures_of(zone, @gate, @gate_at, 0.5)
      packet = BezgelorProtocol.Packets.World.ServerEntityCreate.from_creature(gate)
      assert packet.entity_type == @platform
      assert packet.active_prop_id == @gate_prop
      refute Enum.any?(packet.stats, fn {id, _, _} -> id == 12 end)
    end

    test "it is sent to a player once the warbot is down, not before", %{id: id, zone: zone} do
      [gate] = creatures_of(zone, @gate, @gate_at, 0.5)
      unit = gate.entity.guid

      guid =
        enter(zone, connection(),
          id: id,
          position: @before_the_gate,
          character: [level: 5, faction_id: 166]
        )

      assert MapSet.member?(Instance.hidden_units(zone, guid), unit)

      {:ok, _} = Instance.quest_command(zone, guid, {:add, @a_daring_escape})
      assert MapSet.member?(Instance.hidden_units(zone, guid), unit)

      {:ok, _} = Instance.quest_command(zone, guid, {:step, @a_daring_escape, 1})
      refute MapSet.member?(Instance.hidden_units(zone, guid), unit)
      assert_receive {:connection_message, {:unhide_creature, ^unit}}, 1_000
    end
  end

  defp progress(log, objectives) do
    quest = Map.fetch!(log.quests, @a_daring_escape)
    QuestLog.new([%{quest | objectives: objectives}])
  end
end
