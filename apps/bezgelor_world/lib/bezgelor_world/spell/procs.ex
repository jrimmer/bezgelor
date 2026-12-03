defmodule BezgelorWorld.Spell.Procs do
  @moduledoc """
  Proc auras (Spell4Effects type 14, `BezgelorWorld.Spell.AuraEffects`): when
  their trigger happens to the unit holding them, the aura's caster casts the
  proc's spell. Pure; the zone reports the triggers and runs the casts.

  A Proc row: dataBits00 the trigger, 01 the Spell4 cast, 02 the chance (a
  float, 1.0 = always), 03 the target, 04 the internal cooldown (ms), 05 the
  charges (0 = unlimited).

  No client or NexusForever source names the triggers (the client never sees
  them; NexusForever has no proc code), so the ones the level 1-15 kits use
  are read from how the tables use them (2,637 + 851 rows):

  | Trigger | Meaning | Evidence |
  |---|---|---|
  | 0 | the holder died | Analyze Weakness' debuff resets its cooldown "if the target dies" (60738 -> 60139) |
  | 12 | the holder dealt damage | Psychic Frenzy's "Focus Add" (36163 -> +1 Psi per hit), Eradication ExoSuit's damage proc |
  | 16 | the holder took damage | "On Get Damaged Any ..." rows; Stealth On cancels stealth (38784 -> 72838); Healing Salve heals |
  | 44 | the holder left combat | "On Exit Combat: Stealth - Cooldown" (63366) |
  | 51 | the holder avoided (deflected) an attack | Nano Skin: Evasive's "Deflect Addition" (87860) |
  | 145 | the holder dealt a critical hit | the item specials that act "on critical" (Probing Strike, Pyropulse, Staggering, Vampirism); the Warrior's "On Start" 46707 gives Breaching Strikes' Fluff 54378, which its cast needs |
  | 217 / 218 | the holder entered / left stealth | Nano Skin stances' "Stealth Buff" / "Remove Stealth Buff" |

  Target (dataBits03, designed): 4 is the other unit of the event (the enemy
  damaged: Psychic Frenzy's spell is "Single Target Enemy", Eradication's
  damage proc hits it); anything else is the holder (Healing Salve's heal on
  the damaged ally, Stealth's cancel on the Stalker).
  """

  alias BezgelorWorld.Spell.{Auras, Prerequisite}

  @death 0
  @dealt_damage 12
  @took_damage 16
  @left_combat 44
  @avoided 51
  @dealt_crit 145
  @dealt_multi_hit 251
  # 87: the holder's vital (class resource) changed. Augmented Blade's turn-off (79753: casts
  # 57357 "Spell Remove" while Kinetic Energy is under 250, its condition 37374) and the Warrior's
  # Kinetic Fury (buffs at 500 and 750 Kinetic Energy, removed below) watch it; 22 rows of the
  # level 1-50 kits use it. Designed reading from those rows (no source names the trigger).
  @vital_changed 87
  @entered_stealth 217
  @left_stealth 218

  @target_other 4

  @doc "Trigger ids by name."
  def triggers,
    do: %{
      death: @death,
      dealt_damage: @dealt_damage,
      took_damage: @took_damage,
      left_combat: @left_combat,
      avoided: @avoided,
      dealt_crit: @dealt_crit,
      dealt_multi_hit: @dealt_multi_hit,
      vital_changed: @vital_changed,
      entered_stealth: @entered_stealth,
      left_stealth: @left_stealth
    }

  @doc """
  `trigger` (an atom of `triggers/0`) happened to the unit `holder` (guid)
  holding `auras`; `other` is the event's other unit (the unit damaged or the
  attacker), or nil. Returns `{auras, events, casts}`, `casts` being
  `{caster_guid, request}` for the zone to run (`Spell.Caster.cast/4`, not
  user-initiated).
  """
  @spec fire(Auras.t(), atom(), non_neg_integer(), non_neg_integer() | nil, integer(), keyword()) ::
          {Auras.t(), [Auras.event()], [{non_neg_integer(), map()}]}
  def fire(auras, trigger, holder, other, now, opts \\ []) do
    random = Keyword.get(opts, :random, &:rand.uniform/0)
    id = Map.fetch!(triggers(), trigger)

    unit = Keyword.get(opts, :unit)

    auras
    |> Auras.procs(id)
    |> Enum.filter(&Auras.proc_ready?(&1, now))
    |> Enum.filter(&condition_met?(&1, unit))
    |> Enum.reduce({auras, [], []}, fn aura, {auras, events, casts} ->
      %{proc: proc} = aura

      if proc.spell4_id > 0 and random.() <= proc.chance do
        {auras, fired_events} = Auras.proc_fired(auras, aura, now)
        target = proc_target(aura, holder, other)

        request =
          %{spell4_id: proc.spell4_id, user_initiated: false}
          |> Map.merge(if target && target != aura.caster_guid, do: %{target_id: target}, else: %{})

        {auras, events ++ fired_events, casts ++ [{aura.caster_guid, request}]}
      else
        {auras, events, casts}
      end
    end)
  end

  # A proc's own condition (Proc dataBits06, a Prerequisite the holder must meet): Augmented
  # Blade's turn-off fires only while Kinetic Energy is under 250 (37374). Checked when the
  # caller passes the holder (`opts[:unit]`, the zone does for players); without it, as before.
  defp condition_met?(%{proc: %{condition: id}}, unit)
       when is_integer(id) and id > 0 and is_map(unit),
       do: Prerequisite.met?(id, unit)

  defp condition_met?(_aura, _unit), do: true

  defp proc_target(%{proc: %{target: @target_other}}, _holder, other) when is_integer(other),
    do: other

  defp proc_target(_aura, holder, _other), do: holder
end
