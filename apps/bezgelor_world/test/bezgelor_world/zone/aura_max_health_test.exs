defmodule BezgelorWorld.Zone.AuraMaxHealthTest do
  @moduledoc """
  Max Health from auras in a zone instance: an aura that raises property 7 (BaseHealth) raises
  the maximum the server keeps, which regeneration fills up to; its removal lowers the maximum
  and brings health down to it; an equipment change or a level-up while it is on keeps its share
  in the maximum kept and in the value the client is sent (ServerEntityPropertiesUpdate).
  The aura is the Warrior's Juggernaut stance passive, Spell4 44932 (UnitPropertyModifier on
  property 7, x1.05).
  """
  use ExUnit.Case, async: false

  import BezgelorWorld.TestHelpers, only: [wait_until: 2]

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorWorld.Ability.{Persistence, Wallet}
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @juggernaut 44932
  @max_health 7
  @id 9_477
  @guid EntityId.player(@id)
  @pos {1000.0, 10.0, 1000.0}

  setup do
    Application.put_env(:bezgelor_world, :ability_store, :memory)
    Persistence.reset(@id)
    Wallet.set_memory(@id, 0)
    world_id = 960_000 + System.unique_integer([:positive])
    {:ok, pid} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})

    on_exit(fn ->
      InstanceSupervisor.stop_instance(world_id, 1)
      Persistence.reset(@id)
    end)

    {:ok, zone: {world_id, 1}, pid: pid}
  end

  # A fake connection reporting every packet sent to it as {:sent, opcode, data}.
  defp connection do
    test = self()

    spawn_link(fn ->
      loop = fn loop ->
        receive do
          {:"$gen_cast", {:send_packet, opcode, data}} -> send(test, {:sent, opcode, data})
          _ -> :ok
        end

        loop.(loop)
      end

      loop.(loop)
    end)
  end

  defp enter(zone, pid, level) do
    player = %Entity{
      guid: @guid,
      type: :player,
      name: "Stance",
      level: level,
      position: @pos,
      rotation: {0.0, 0.0, 0.0},
      health: 1000,
      max_health: 1000
    }

    character = %{
      id: @id,
      name: "Stance",
      race: 1,
      sex: 0,
      class: 1,
      level: level,
      faction_id: 167
    }

    :ok = Instance.enter(zone, player, character, connection())
    :sys.get_state(pid)
  end

  defp entity(pid), do: :sys.get_state(pid).entities[@guid]

  defp juggernaut?(pid) do
    (:sys.get_state(pid).player_info[@guid][:auras] || %{})
    |> Map.values()
    |> Enum.any?(&(&1.spell4_id == @juggernaut))
  end

  defp stance(pid, on?) do
    if on?,
      do: send(pid, {:spec_auras, @guid, [], [@juggernaut]}),
      else: send(pid, {:spec_auras, @guid, [@juggernaut], []})

    assert wait_until(fn -> juggernaut?(pid) == on? end, 3_000)
    :sys.get_state(pid)
  end

  # x1.05 is a float32 in the table (1.0499999523); the packet tests below check that the
  # maximum kept is the one the client is sent.
  defp assert_raised(raised, base) do
    assert raised > base
    assert abs(raised - base * 1.05) <= 1, "#{raised} is not #{base} x 1.05"
  end

  defp drain do
    receive do
      {:sent, _, _} -> drain()
    after
      0 -> :ok
    end
  end

  # The values of Max Health in the full ServerEntityPropertiesUpdate packets sent so far (the
  # ones of an equipment change or a level-up list many properties; an aura change sends one).
  defp sent_max_health_values(ms \\ 200) do
    receive do
      {:sent, :server_entity_properties_update, <<_unit::little-32, count, rest::binary>>}
      when count > 1 ->
        entries =
          for <<p, base::little-float-32,
                value::little-float-32 <- binary_part(rest, 0, count * 9)>>, do: {p, base, value}

        value = for({@max_health, _base, value} <- entries, do: trunc(value)) |> List.first()
        [value | sent_max_health_values(ms)]

      {:sent, _, _} ->
        sent_max_health_values(ms)
    after
      ms -> []
    end
  end

  test "a Max Health aura: regeneration fills to the raised maximum; removal clamps", %{
    zone: zone,
    pid: pid
  } do
    enter(zone, pid, 15)
    base = entity(pid).max_health
    assert entity(pid).health == base

    stance(pid, true)
    raised = entity(pid).max_health
    assert_raised(raised, base)
    # A rising maximum leaves health where it was; regeneration (out of combat) then fills it.
    assert wait_until(fn -> entity(pid).health == raised end, 5_000),
           "health stopped at #{entity(pid).health} of #{raised}"

    stance(pid, false)
    assert entity(pid).max_health == base
    assert entity(pid).health == base
  end

  test "an equipment change keeps the aura's share, kept and sent", %{zone: zone, pid: pid} do
    enter(zone, pid, 15)
    base = entity(pid).max_health
    stance(pid, true)
    raised = entity(pid).max_health
    assert raised > base
    drain()

    Instance.refresh_equipment(zone, @guid)
    :sys.get_state(pid)

    assert entity(pid).max_health == raised
    assert [^raised | _] = sent_max_health_values()
  end

  test "a level-up keeps the aura's share, kept and sent", %{zone: zone, pid: pid} do
    enter(zone, pid, 9)
    stance(pid, true)
    drain()

    # Level 9 to 10 (the experience total of level 10).
    Instance.grant_xp_to(zone, @guid, 23_860, 0)
    assert wait_until(fn -> entity(pid).level == 10 end, 3_000)
    state = :sys.get_state(pid)

    level_10_base =
      BezgelorWorld.Spell.PlayerProperties.max_health(state.player_info[@guid].properties)

    raised = entity(pid).max_health
    assert_raised(raised, level_10_base)
    assert raised in sent_max_health_values()
  end
end
