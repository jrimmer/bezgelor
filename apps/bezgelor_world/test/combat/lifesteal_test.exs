defmodule BezgelorWorld.Combat.LifestealTest do
  @moduledoc """
  Lifesteal (RatingLifesteal 25 over BaseLifesteal 137, GameFormula 1233): a player's hits
  heal it for its lifesteal share of what they take off the victim's health and shield.
  Before, the value was computed (the character sheet's) and never healed anyone.

  The hits go through `Caster.periodic_tick/3` (a damage-over-time tick), which runs the
  same hit code as a direct cast (`damage_target`), with every roll at the top of its range:
  no deflect, crit or glance.
  """
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.ServerCombatLog
  alias BezgelorWorld.Spell.{Caster, DamageCalculator}

  @player 1
  @creature 2

  defp float_bits(f), do: <<f::float-32>> |> :binary.decode_unsigned(:big)

  defp attacker(type, rating) do
    %{
      guid: @player,
      type: type,
      level: 20,
      health: 1_000,
      max_health: 10_000,
      shield: 0,
      max_shield: 0,
      alive?: true,
      properties: if(rating, do: %{25 => rating}, else: %{})
    }
  end

  defp victim(opts \\ []) do
    %{
      guid: @creature,
      type: :creature,
      level: 20,
      health: Keyword.get(opts, :health, 1_000_000),
      max_health: 1_000_000,
      shield: 0,
      max_shield: 0,
      absorb: Keyword.get(opts, :absorb, 0),
      alive?: true,
      properties: %{42 => 0.0}
    }
  end

  # A physical damage-over-time row: 500 damage a tick.
  defp dot(caster) do
    effect = %{
      id: 1,
      effectType: 8,
      damageType: 1,
      dataBits00: float_bits(1.0),
      dataBits01: 500,
      tickTime: 1_000,
      durationTime: 5_000
    }

    %{
      effect_unique_id: 7,
      caster_guid: caster.guid,
      spell4_id: 100,
      periodic: %{effect: effect, spell4: %{id: 100}, caster: caster, tick_ms: 1_000}
    }
  end

  defp tick(caster, victim),
    do: Caster.periodic_tick(dot(caster), victim, random: fn _low, high -> high - 1 end)

  defp dealt(actions), do: Enum.sum(for {:damage, @creature, n, _source} <- actions, do: n)
  defp heals(actions), do: for({:heal, @player, n} <- actions, do: n)

  test "a player's hit heals it for its lifesteal share of the damage" do
    caster = attacker(:player, 5_000.0)
    share = DamageCalculator.lifesteal(caster)
    assert share > 0.0, "a lifesteal rating of 5000 gives no lifesteal"

    actions = tick(caster, victim())
    assert dealt(actions) > 0
    assert heals(actions) == [round(dealt(actions) * share)]
  end

  property "more lifesteal rating never heals less" do
    check all(
            a <- StreamData.float(min: 0.0, max: 20_000.0),
            b <- StreamData.float(min: 0.0, max: 20_000.0)
          ) do
      {low, high} = {min(a, b), max(a, b)}

      assert DamageCalculator.lifesteal(attacker(:player, low)) <=
               DamageCalculator.lifesteal(attacker(:player, high))
    end
  end

  test "nothing heals when nothing reached health or shield (an absorb took it all)" do
    actions = tick(attacker(:player, 5_000.0), victim(absorb: 10_000_000))
    assert dealt(actions) == 0
    assert heals(actions) == []
  end

  test "overkill does not count" do
    caster = attacker(:player, 5_000.0)
    actions = tick(caster, victim(health: 10))
    assert dealt(actions) == 10

    assert heals(actions) ==
             [round(10 * DamageCalculator.lifesteal(caster))] |> Enum.reject(&(&1 == 0))
  end

  test "a creature's lifesteal is not applied" do
    assert heals(tick(attacker(:creature, 5_000.0), victim())) == []
  end

  # The heal number of a Transference: the CombatLogHeal a Heal sends, from the player to itself.
  defp heal_log(amount, spell4_id) do
    {:ok, w} =
      ServerCombatLog.write(
        %ServerCombatLog{
          entry:
            {:heal,
             %{
               amount: amount,
               overheal: 0,
               effect_type: 0x0A,
               cast_data: %{
                 caster_id: @player,
                 target_id: @player,
                 spell4_id: spell4_id,
                 combat_result: 2
               }
             }}
        },
        PacketWriter.new()
      )

    PacketWriter.to_binary(w)
  end

  # Lifesteal's entry: the client's CombatLogLifeSteal (type 9), the player and the health it stole.
  defp life_steal_log(amount) do
    {:ok, w} =
      ServerCombatLog.write(%ServerCombatLog{entry: {:life_steal, %{unit_id: @player, amount: amount}}}, PacketWriter.new())

    PacketWriter.to_binary(w)
  end

  defp logs(actions), do: for({:to_all, :server_combat_log, bin} <- actions, do: bin)

  test "a lifesteal heal is logged as the client's LifeSteal entry, at full health too" do
    caster = attacker(:player, 5_000.0)
    actions = tick(caster, victim())
    [healed] = heals(actions)
    assert life_steal_log(healed) in logs(actions)
    # One entry for the hit, one for the lifesteal: no second heal line in the combat log.
    assert length(logs(actions)) == 2

    # At full health: the entry still goes out with the whole share (retail logged one after every
    # player hit); the zone caps the heal itself.
    full = %{caster | health: caster.max_health}
    actions = tick(full, victim())
    assert life_steal_log(healed) in logs(actions)
    assert heals(actions) == [healed]
  end

  # Nano Virus's damage over time (Spell4 70744): a Transference, dataBits05 the share it heals.
  test "a Transference tick heals its caster with a heal number (Nano Virus)" do
    caster = attacker(:player, nil)

    drain = %{
      effect_unique_id: 8,
      caster_guid: caster.guid,
      spell4_id: 70744,
      periodic: %{
        effect: %{
          id: 2,
          effectType: 5,
          damageType: 2,
          dataBits02: float_bits(1.0),
          dataBits03: 500,
          dataBits05: float_bits(1.0),
          tickTime: 1_000,
          durationTime: 5_000
        },
        spell4: %{id: 70744},
        caster: caster,
        tick_ms: 1_000
      }
    }

    actions = Caster.periodic_tick(drain, victim(), random: fn _low, high -> high - 1 end)
    assert dealt(actions) > 0
    assert heals(actions) == [dealt(actions)]
    assert heal_log(dealt(actions), 70744) in logs(actions)
  end
end
