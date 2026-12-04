defmodule BezgelorWorld.Scripts.ProtogamesAcademy.Cycle do
  @moduledoc """
  The interrupt-armor cycle the Academy teaches ("IA Cycle" in the client's spell texts): the
  boss raises a shield (immune to damage), casts Shield and Destroy and opens a few points of
  interrupt armor; the group has to break the armor with interrupts, and the interrupt that gets
  through cancels the cast and gives a Moment of Opportunity. A cast that completes is a failure:
  every player loses a share of their health (the second time all of it) and the boss tries again.

  Used by Invulnotron, Gromka and Iruki (`Scripts.ProtogamesAcademy.*`). The values come from the
  encounter's `extra.cycle` block of `protogames-academy.json`:

      "cycle": {"armor": 3, "first_ms": 4000, "gap_ms": 4000, "retry_ms": 5000,
                "fail_share": [0.6, 1.0],
                "variants": {"1": {"spell": 76101, "cast_ms": 30000},
                             "2": {"spell": 76109, "cast_ms": 30000, "start_aura": 76110, "for_ms": 4000}}}

  A variant is chosen by the boss's phase. `start_aura` is an effect the cast puts on every player when
  it begins (the tether, the disarm; the guide: "at the beginning of the second cast, the players are
  pushed back and tethered"), taken off after `for_ms` or when the cast is interrupted.

  A module that uses it keeps `Cycle.fresh/0` in its state, calls `schedule/2` after it enters combat
  and after damage (a new phase starts a new cycle), `begin/1` on `:cycle_begin`, `finish/1` on
  `:cycle_end`, `release/1` on `:cycle_release`, `interrupted/2` from `on_interrupted` and `reset/1`
  when the fight ends.

  Signals to the map script: `shield_failed` (`%{"boss" => id}`). Events: `encounter.mechanic`
  (`shield` up / interrupted / failed).

  What the group hears (as observed in play): when the cast begins, the Datachron's tip for Invulnotron
  (723903) and Iruki (725331) and, with the tether, 725101 (`ProtogamesAcademy.tip/2`); Invulnotron
  interrupted, Phineas: "The contestants succeeded in interrupting their foe..." (636097).
  """

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.ProtogamesAcademy

  @shield_tips %{"invulnotron" => 723_903, "iruki" => 725_331}
  @tether_tip 725_101
  @tether 76_109
  @interrupt_lines %{"invulnotron" => 636_097}

  @slack_ms 300

  @doc "The state a cycle keeps."
  def fresh, do: %{cycle: nil, fails: 0, started: nil, pending: false, retry: nil}

  @doc "The cycle block of the encounter."
  def config(ctx), do: Map.get(Context.args(ctx).extra || %{}, "cycle", %{})

  @doc """
  Plan the next cycle: `:first` after the pull, `:phase` after damage (when the phase changed and no
  cycle runs). Returns `:ok` or `{actions, state}`.
  """
  def schedule(ctx, :first) do
    s = Context.state(ctx)

    {[{:timer, :cycle_begin, config(ctx)["first_ms"] || 4000}],
     %{s | pending: true, started: nil, cycle: nil, fails: 0, retry: nil}}
  end

  def schedule(ctx, :phase) do
    s = Context.state(ctx)

    if s.phase != nil and s.cycle == nil and not s.pending and s.started != s.phase do
      {[{:timer, :cycle_begin, config(ctx)["gap_ms"] || 4000}], %{s | pending: true}}
    else
      :ok
    end
  end

  @doc "The variant to start: a retry's, else the phase's."
  def variant(s), do: s.retry || s.phase || 1

  @doc "Start the cycle of the current phase (or the retry of a failed one)."
  def begin(ctx) do
    s = Context.state(ctx)
    cfg = config(ctx)
    variants = cfg["variants"] || %{}
    key = to_string(variant(s))
    v = variants[key] || variants |> Enum.max_by(fn {k, _} -> k end) |> elem(1)
    aura = v["start_aura"]
    players = live_players(ctx)

    start =
      if aura do
        for(p <- players, do: {:apply_aura, p.guid, aura}) ++
          [{:timer, :cycle_release, v["for_ms"] || 4000}]
      else
        []
      end

    actions =
      [
        {:set_interrupt_armor, :self, cfg["armor"] || 2},
        {:set_flags, :self, %{invulnerable: true}},
        {:cast, :self, v["spell"], :self}
      ] ++
        start ++ [{:timer, :cycle_end, (v["cast_ms"] || 30_000) + @slack_ms}]

    mechanic(ctx, "shield", "up")
    boss = Context.args(ctx).encounter_id
    name = Context.args(ctx).name

    talk =
      for(
        {tip, true} <- [
          {@shield_tips[boss], Map.has_key?(@shield_tips, boss)},
          {@tether_tip, v["spell"] == @tether}
        ],
        do: ProtogamesAcademy.tip(tip, name)
      )

    {actions ++ talk,
     %{
       s
       | cycle: %{variant: variant(s), spell: v["spell"], aura: aura},
         started: s.phase,
         pending: false,
         retry: nil
     }}
  end

  @doc "`:cycle_release`: the tether or the disarm ends."
  def release(ctx) do
    case Context.state(ctx).cycle do
      %{aura: aura} when is_integer(aura) ->
        for(p <- Context.players(ctx), do: {:remove_aura, p.guid, aura})

      _ ->
        :ok
    end
  end

  @doc """
  An interrupt got through the armor: the cast stops, the shield goes, the effects on the players end.
  `:ok` when the cast that stopped is not the cycle's.
  """
  def interrupted(ctx, spell4_ids) do
    s = Context.state(ctx)

    case s.cycle do
      %{spell: spell} = cycle ->
        if spell in spell4_ids do
          mechanic(ctx, "shield", "interrupted")

          {[{:cancel_timer, :cycle_end}, {:cancel_timer, :cycle_release}] ++
             clear_aura(ctx, cycle) ++
             [{:set_interrupt_armor, :self, -1}, {:set_flags, :self, %{invulnerable: false}}] ++
             for(
               l <- [@interrupt_lines[Context.args(ctx).encounter_id]],
               l != nil,
               do: ProtogamesAcademy.say(l)
             ), %{s | cycle: nil, retry: nil}}
        else
          :ok
        end

      _ ->
        :ok
    end
  end

  @doc "`:cycle_end`: the cast completed. Everyone pays, the boss tries again."
  def finish(ctx) do
    s = Context.state(ctx)

    case s.cycle do
      nil ->
        :ok

      %{variant: variant} = cycle ->
        cfg = config(ctx)
        shares = cfg["fail_share"] || [1.0]
        share = Enum.at(shares, min(s.fails, length(shares) - 1))
        mechanic(ctx, "shield", "failed")

        hurt =
          for p <- live_players(ctx), p.max_health do
            amount =
              if share >= 1.0,
                do: max(p.health || p.max_health, 1),
                else: max(trunc(p.max_health * share), 1)

            {:hurt, p.guid, amount, nil}
          end

        boss = Context.args(ctx).encounter_id

        {clear_aura(ctx, cycle) ++
           hurt ++
           [
             {:signal, :map, "shield_failed", %{"boss" => boss}},
             {:timer, :cycle_begin, cfg["retry_ms"] || 5000}
           ], %{s | cycle: nil, fails: s.fails + 1, retry: variant, pending: true}}
    end
  end

  @doc "The fight is over (wipe or death): the state goes back, the effects on the players end."
  def reset(ctx) do
    s = Context.state(ctx)
    actions = if s.cycle, do: clear_aura(ctx, s.cycle), else: []
    {actions, Map.merge(s, fresh())}
  end

  defp clear_aura(ctx, %{aura: aura}) when is_integer(aura),
    do: for(p <- Context.players(ctx), do: {:remove_aura, p.guid, aura})

  defp clear_aura(_ctx, _cycle), do: []

  defp live_players(ctx), do: Enum.filter(Context.players(ctx), & &1.alive?)

  defp mechanic(ctx, mechanic, outcome) do
    Bezgelor.Events.emit(:encounter_mechanic, %{
      character_id: nil,
      name: Context.args(ctx).name,
      mechanic: mechanic,
      outcome: outcome
    })
  end
end
