defmodule BezgelorWorld.Spell.CCResilienceTest do
  @moduledoc """
  CC resilience (Spell.CCResilience). The expected factors are the client's own: its routine
  (0x140466000, GameFormula 1274 on property 64, capped at 40 %, taken from property 165 and
  clamped to 0..2.0) run on the same inputs.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{Caster, CCResilience, PlayerProperties}

  defp unit(level, props), do: %{level: level, properties: props}

  test "no resilience and the default modifier: the full duration" do
    assert CCResilience.duration_factor(unit(50, %{})) == 1.0
    assert CCResilience.scale(%{duration: 4000}, unit(50, %{})) == %{duration: 4000}
  end

  test "resilience shortens crowd control as the client computes it, at most 40 %" do
    for {rating, factor} <- [{0, 1.0}, {1_000, 0.95}, {5_000, 0.75}, {8_000, 0.6377}, {20_000, 0.60}] do
      assert_in_delta CCResilience.duration_factor(unit(50, %{64 => rating / 1})), factor, 1.0e-4
    end

    assert_in_delta CCResilience.duration_factor(unit(10, %{64 => 200.0})), 0.95, 1.0e-4
    assert CCResilience.scale(%{duration: 4000}, unit(50, %{64 => 5_000.0})).duration == 3_000
  end

  test "a CC Duration Modifier above 1 lengthens it, up to twice (the client's clamp)" do
    # A rune set's debuff (82732) adds 0.1 to property 165, "Heavy Hitter" (82160) 0.15.
    assert_in_delta CCResilience.duration_factor(unit(50, %{165 => 1.2, 64 => 1_000.0})), 1.15, 1.0e-4
    assert_in_delta CCResilience.duration_factor(unit(50, %{165 => 1.5})), 1.5, 1.0e-6
    assert CCResilience.duration_factor(unit(50, %{165 => 3.0})) == 2.0
    assert CCResilience.scale(%{duration: 4000}, unit(50, %{165 => 1.5})).duration == 6_000
  end

  test "nothing left of it: the state does not land (a duration of 0 would last until removed)" do
    assert CCResilience.duration_factor(unit(50, %{165 => 0.0, 64 => 1.0e9})) == 0.0
    assert CCResilience.scale(%{duration: 4000}, unit(50, %{165 => 0.0})) == nil
  end

  # Kick (Warrior, 38017): its knockdown (CCState 8) on a creature, through the caster.
  defp kick(target_props) do
    warrior = %{
      guid: 0x2000_0001,
      type: :player,
      entity_type: 20,
      position: {100.0, 0.0, 100.0},
      rotation: {1.5, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 166,
      level: 6,
      health: 300,
      max_health: 600,
      shield: 0,
      max_shield: 0,
      properties: PlayerProperties.base(1, 6) |> Map.put(36, 100.0) |> Map.put(35, 100.0),
      alive?: true,
      class: 1,
      vitals: %{6 => 1000.0},
      abilities: [],
      action_set: [],
      auras: [],
      stealthed?: false
    }

    mob = %{
      guid: 0x4000_0001,
      type: :creature,
      entity_type: 0,
      position: BezgelorCore.Telegraph.point_for_telegraph({100.0, 0.0, 100.0}, 1.5 + :math.pi() / 2, 3.0),
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 171,
      level: 3,
      health: 5_000,
      max_health: 5_000,
      shield: 0,
      max_shield: 0,
      properties: target_props,
      alive?: true,
      vitals: %{},
      interrupt_armor: 0
    }

    world = %{
      units_near: fn _position, _radius -> [warrior, mob] end,
      unit: fn guid -> Enum.find([warrior, mob], &(&1.guid == guid)) end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 9_999
        low, _high -> low
      end,
      effect_id: fn -> System.unique_integer([:positive]) end
    }

    {caster, actions} = Caster.cast(Caster.new(), %{spell4_base_id: 38017}, warrior, 0)
    drain(caster, warrior, actions, [], world)
  end

  defp drain(_caster, _unit, [], done, _world), do: done

  defp drain(caster, unit, [action | rest], done, world) do
    case action do
      {:schedule, delay, id} ->
        {caster, more} = Caster.execute(caster, id, unit, delay, world)
        drain(caster, unit, rest ++ more, [action | done], world)

      _ ->
        drain(caster, unit, rest, [action | done], world)
    end
  end

  defp knockdowns(actions), do: for({:apply_aura, 0x4000_0001, %{cc_state: 8} = a} <- actions, do: a.duration)

  test "through the caster: the knockdown is scaled, and a factor of 0 puts none on" do
    [full] = knockdowns(kick(%{}))
    assert full > 0
    assert knockdowns(kick(%{165 => 1.5})) == [trunc(full * 1.5)]
    assert knockdowns(kick(%{165 => 0.0})) == []
  end
end
