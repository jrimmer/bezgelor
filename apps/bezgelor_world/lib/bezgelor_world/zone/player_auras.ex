defmodule BezgelorWorld.Zone.PlayerAuras do
  @moduledoc """
  A player's auras as its zone instance keeps them (player info `:auras`, a
  `BezgelorWorld.Spell.Auras` container), as pure functions. Each returns the
  new player info, what to send (`{:to_all, opcode, binary}`, as
  `Zone.PlayerResources`, and `{:to_player, ...}` for the player alone: a Tether's
  ServerEntityCCTetherUnit) and a `changes` map the zone acts on:

    * `:properties` - properties a modifier aura changed (send the player
      its new values);
    * `:stealth` - `:entered` / `:left` (procs 217 / 218, creatures lose
      the player);
    * `:interrupt_armor` - the new total when it changed (Stat 21 went out);
    * `:reputation_overrides` - `{set, removed}` when a ReputationModify aura changed them: the
      overrides now in force that are new or changed (`%{faction => amount}`) and the factions
      that have none any more (`reputation_overrides/1`);
    * `:faction` - `{:set, faction}` or `:restored` when a FactionSet aura changed the player's
      faction (`faction/1`);
    * `:absorb_gone` - an absorb shield's aura went (clear the pool);
    * `:cc` - CC states that landed (interrupt the player's cast);
    * `:events` - the raw `Spell.Auras` events.

  Players have no base interrupt armor; theirs comes from ModifyInterruptArmor
  auras (`BezgelorWorld.Spell.InterruptArmor`).
  """

  import Bitwise

  require Logger

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.{
    ServerEntityCCTetherUnit,
    ServerEntityStatUpdateInteger,
    ServerUnitStealth
  }

  alias BezgelorProtocol.Packets.World.Housing.ServerShowActionBar
  alias BezgelorWorld.Spell.{AuraPackets, Auras, InterruptArmor, Prerequisite}
  alias BezgelorProtocol.Packets.World.Housing.ServerShowActionBar

  @stat_interrupt_armor 21

  @type outbound :: [{:to_all | :to_player, atom(), binary()}]

  @doc "An aura lands on the player."
  @spec apply(map(), non_neg_integer(), map(), integer(), non_neg_integer() | nil) ::
          {map(), outbound(), map()}
  def apply(info, guid, aura, now, stack_count \\ nil) do
    before = auras(info)
    {after_auras, events} = Auras.add(before, aura, now, stack_count)
    finish(info, guid, before, after_auras, events)
  end

  @doc "Update an existing aura's stack count from zone state."
  @spec set_stack_count(map(), non_neg_integer(), non_neg_integer(), non_neg_integer()) ::
          {map(), outbound(), map()}
  def set_stack_count(info, guid, spell4_id, count) do
    before = auras(info)
    {after_auras, events} = Auras.set_stack_count(before, spell4_id, count)
    finish(info, guid, before, after_auras, events)
  end

  @doc "Remove the auras `selector` picks (`Spell.Auras.selector/1`)."
  @spec remove(map(), non_neg_integer(), term(), atom(), keyword()) :: {map(), outbound(), map()}
  def remove(info, guid, selector, reason, opts \\ []) do
    before = auras(info)
    {after_auras, events} = Auras.remove(before, selector, reason, opts)

    if events != [],
      do: Logger.debug("[Auras] #{guid}: #{length(events)} aura(s) removed (#{reason})")

    finish(info, guid, before, after_auras, events)
  end

  @doc "Auras that ran out by `now`."
  @spec expire(map(), non_neg_integer(), integer()) :: {map(), outbound(), map()}
  def expire(info, guid, now) do
    before = auras(info)

    if map_size(before) == 0 do
      {info, [], %{}}
    else
      {after_auras, events} = Auras.expire(before, now)
      finish(info, guid, before, after_auras, events)
    end
  end

  @doc """
  Auras whose persistence prerequisites (`aura.persistence`) the player no
  longer meets (`unit` is its spell unit), removed with reason `:persistence`.
  The caster-persistence prerequisites are in the same list, and for a player's
  aura on itself the caster is the player: a Power Charge stack (gate 903, in
  combat) goes when the player leaves combat.
  """
  @spec check_persistence(map(), non_neg_integer(), map()) :: {map(), outbound(), map()}
  def check_persistence(info, guid, unit) do
    # The other unit of a check is the aura's caster: a count of the stacks "the other unit put on
    # it" (type 60) reads the caster's own (Kinetic Rage 79757 on the Warrior, prerequisite 38758).
    failing = fn a ->
      unit = with_caster(unit, Map.get(a, :caster_guid))
      Enum.any?(Map.get(a, :persistence, []), &(not Prerequisite.met?(&1, unit)))
    end

    if Enum.any?(Map.values(auras(info)), &(Map.get(&1, :persistence, []) != [])),
      do: remove(info, guid, failing, :persistence),
      else: {info, [], %{}}
  end

  defp with_caster(unit, nil), do: unit
  defp with_caster(unit, caster_guid), do: Map.put(unit, :prerequisite_other, caster_guid)

  @doc "Periodic auras due a tick: `{info, due}`."
  @spec advance_ticks(map(), integer()) :: {map(), [map()]}
  def advance_ticks(info, now) do
    case auras(info) do
      auras when map_size(auras) == 0 ->
        {info, []}

      auras ->
        {auras, due} = Auras.advance_ticks(auras, now)
        {Map.put(info, :auras, auras), due}
    end
  end

  @doc """
  An interrupting CC hit the player: an aura's interrupt armor point goes
  (`:blocked`), or there was none (`:applies`).
  """
  @spec interrupt_armor_hit(map(), non_neg_integer()) :: {:blocked | :applies, map(), outbound()}
  def interrupt_armor_hit(info, guid) do
    case InterruptArmor.hit(0, auras(info)) do
      {:blocked, _base, auras} ->
        info = Map.put(info, :auras, auras)
        {:blocked, info, [armor_stat(guid, Auras.interrupt_armor(auras))]}

      {:applies, _base, _auras} ->
        {:applies, info, []}
    end
  end

  @doc "The player's current interrupt armor."
  @spec interrupt_armor(map()) :: non_neg_integer()
  def interrupt_armor(info), do: Auras.interrupt_armor(auras(info))

  @doc "Is the player stealthed?"
  @spec stealthed?(map()) :: boolean()
  def stealthed?(info), do: Auras.stealthed?(auras(info))

  @doc "Does an AggroImmune aura keep creatures from starting a fight with the player?"
  @spec aggro_immune?(map()) :: boolean()
  def aggro_immune?(info), do: Auras.aggro_immune?(auras(info))

  @doc """
  Fire the player's procs for `trigger` (`Spell.Procs`, `opts` passed on): `{info, outbound,
  changes, casts}`.
  """
  @spec fire_procs(map(), non_neg_integer(), atom(), non_neg_integer() | nil, integer(), keyword()) ::
          {map(), outbound(), map(), [{non_neg_integer(), map()}]}
  def fire_procs(info, guid, trigger, other, now, opts \\ []) do
    before = auras(info)

    case BezgelorWorld.Spell.Procs.fire(before, trigger, guid, other, now, opts) do
      {_auras, [], []} ->
        {info, [], %{}, []}

      {after_auras, events, casts} ->
        {info, out, changes} = finish(info, guid, before, after_auras, events)
        {info, out, changes, casts}
    end
  end

  defp auras(info), do: Map.get(info, :auras) || %{}

  defp finish(info, guid, before, after_auras, events) do
    info = Map.put(info, :auras, after_auras)
    {info, direction} = stun_events(info, events)
    packets = direction ++ for {opcode, bin} <- AuraPackets.for_events(guid, events, after_auras), do: {:to_all, opcode, bin}
    # A Tether: the player's own client holds it to the anchor (Spell.Tether).
    packets = packets ++ for({:added, %{tether: %{anchor_id: anchor}}} <- events, do: tether_unit(anchor))
    # An ActionBarSet: the holder's client shows the bar while the aura lasts.
    packets = packets ++ for(event <- events, bar = action_bar_event(info, guid, event), do: bar)
    packets = packets ++ floating_bar(guid, before, after_auras)
    changes = changes(before, after_auras, events)

    armor =
      case changes do
        %{interrupt_armor: value} -> [armor_stat(guid, value)]
        _ -> []
      end

    # The client sets a unit's stealth state only from this message (or the create flag): without it
    # the stealth aura is just a buff, and its own Stealth prerequisite (Analyze Weakness) fails.
    stealth =
      case changes do
        %{stealth: change} -> [stealth_packet(guid, change == :entered)]
        _ -> []
      end

    {info, packets ++ stealth ++ armor, changes}
  end

  @doc """
  The Faction2 a FactionSet aura gives the player (the newest such aura's), or nil: the player is
  of its character's faction.
  """
  @spec faction(map()) :: non_neg_integer() | nil
  def faction(info), do: info |> auras() |> faction_of()

  @doc """
  The reputation a player's ReputationModify auras stand in for, `%{faction => amount}` (the newest
  aura of a faction wins): its client reads them first (ServerReputationOverrideAdd), and so does
  the zone (`with_overrides/2`).
  """
  @spec reputation_overrides(map()) :: %{non_neg_integer() => float()}
  def reputation_overrides(info), do: info |> auras() |> overrides_of()

  @doc "A player's reputation (`Faction2 id -> amount`) as its ReputationModify auras make it."
  @spec with_overrides(map(), map()) :: map()
  def with_overrides(reputation, info), do: Map.merge(reputation || %{}, reputation_overrides(info))

  defp overrides_of(auras) do
    auras
    |> Map.values()
    |> Enum.filter(&match?({_, _}, Map.get(&1, :reputation_override)))
    |> Enum.sort_by(&Map.get(&1, :effect_unique_id, 0))
    |> Map.new(& &1.reputation_override)
  end

  defp faction_of(auras) do
    auras
    |> Map.values()
    |> Enum.filter(&is_integer(Map.get(&1, :faction_set)))
    |> Enum.max_by(&Map.get(&1, :effect_unique_id, 0), fn -> nil end)
    |> case do
      nil -> nil
      aura -> aura.faction_set
    end
  end

  # ShortcutSet 7 (FloatingSpellBar) of ServerShowActionBar.
  @floating_spell_bar 7

  @doc """
  The ActionBarShortcutSet of the player's floating bar (an ActionBarSet aura, `floating_bar`):
  the newest such aura's, or nil.
  """
  @spec floating_bar(map()) :: non_neg_integer() | nil
  def floating_bar(info) do
    info
    |> auras()
    |> floating_bar_of()
  end

  defp floating_bar_of(auras) do
    auras
    |> Map.values()
    |> Enum.filter(&is_integer(Map.get(&1, :floating_bar)))
    |> Enum.max_by(&Map.get(&1, :effect_unique_id, 0), fn -> nil end)
    |> case do
      nil -> nil
      aura -> aura.floating_bar
    end
  end

  # The floating bar follows the auras: ServerShowActionBar with the set when one lands, with set
  # 0 when the last goes. That set 0 hides the bar is a guess: no capture shows how retail ended a
  # spell's bar (the Wildstarproject's NexusForever server sends the same).
  defp floating_bar(guid, before, after_auras) do
    case {floating_bar_of(before), floating_bar_of(after_auras)} do
      {same, same} -> []
      {_, set} -> [show_action_bar(guid, set || 0)]
    end
  end

  defp show_action_bar(guid, set) do
    {:ok, writer} =
      ServerShowActionBar.write(
        %ServerShowActionBar{
          shortcut_set: @floating_spell_bar,
          shortcut_set_id: set,
          unit_id: guid
        },
        PacketWriter.new()
      )

    {:to_player, :server_show_action_bar, PacketWriter.to_binary(writer)}
  end

  @doc "ServerUnitStealth (0x08F5) for a unit, to everyone who sees it."
  @spec stealth_packet(non_neg_integer(), boolean()) :: {:to_all, atom(), binary()}
  def stealth_packet(guid, stealthed?) do
    {:ok, writer} =
      ServerUnitStealth.write(
        %ServerUnitStealth{unit_id: guid, stealthed: stealthed?},
        PacketWriter.new()
      )

    {:to_all, :server_unit_stealth, PacketWriter.to_binary(writer)}
  end

  @doc "What `events` changed (see the module doc)."
  @spec changes(map(), map(), [Auras.event()]) :: map()
  def changes(before, after_auras, events) do
    touched = for {kind, a, _} <- events, kind == :removed, do: a
    touched = touched ++ for({:added, a} <- events, do: a)

    properties = for %{modifier: %{property: p}} <- touched, uniq: true, do: p

    stealth =
      case {Auras.stealthed?(before), Auras.stealthed?(after_auras)} do
        {false, true} -> :entered
        {true, false} -> :left
        _ -> nil
      end

    armor_before = Auras.interrupt_armor(before)
    armor_after = Auras.interrupt_armor(after_auras)

    faction =
      case {faction_of(before), faction_of(after_auras)} do
        {same, same} -> nil
        {_, nil} -> :restored
        {_, set} -> {:set, set}
      end

    {old_overrides, new_overrides} = {overrides_of(before), overrides_of(after_auras)}

    overrides =
      if old_overrides == new_overrides,
        do: nil,
        else:
          {Map.reject(new_overrides, fn {f, v} -> Map.get(old_overrides, f) == v end),
           Map.keys(old_overrides) -- Map.keys(new_overrides)}

    %{events: events, properties: properties}
    |> put_if(stealth != nil, :stealth, stealth)
    |> put_if(overrides != nil, :reputation_overrides, overrides)
    |> put_if(faction != nil, :faction, faction)
    |> put_if(armor_before != armor_after, :interrupt_armor, armor_after)
    # (A re-cast shield replaces the old aura but keeps its new pool.)
    |> put_if(
      Enum.any?(events, &match?({:removed, %{absorb: true}, reason} when reason != :replaced, &1)),
      :absorb_gone,
      true
    )
    |> put_if(true, :cc, for({:added, %{cc_state: cc}} when is_integer(cc) <- events, do: cc))
  end

  defp put_if(map, true, key, value), do: Map.put(map, key, value)
  defp put_if(map, false, _key, _value), do: map

  @doc "Stat 21 (InterruptArmour) for a unit, to everyone."
  def armor_stat(guid, value) do
    {:ok, writer} =
      ServerEntityStatUpdateInteger.write(
        %ServerEntityStatUpdateInteger{unit_id: guid, stat: @stat_interrupt_armor, value: value},
        PacketWriter.new()
      )

    {:to_all, :server_entity_stat_update_integer, PacketWriter.to_binary(writer)}
  end

  # -- stun breakout -------------------------------------------------------------------
  #
  # A stunned player breaks out by pressing the direction the server names
  # (ServerCCStateStunDirection, before the stun's ServerEntityCCStateSet), as the
  # client's own breakout bar counts it (GameFormula 1108: a 250 ms tick, 0.65):
  # a stun of D ms has D / 250 ticks and needs 0.65 x D / 250 presses; pressing
  # the direction counts one, holding it one more per tick; a wrong direction
  # lowers what is needed to `needed x (ticks - wrong) / ticks`. The client
  # reports its direction keys when they change (ClientCCStateStunUpdate).

  @stun 0
  @breakout_tick_ms 250
  @breakout_share 0.65
  @directions [1, 2, 4, 8]

  defp stun_events(info, events) do
    Enum.reduce(events, {info, []}, fn
      {:added, %{cc_state: @stun} = aura}, {info, packets} ->
        duration = max(Map.get(aura, :duration, 0) || 0, @breakout_tick_ms)
        ticks = max(div(duration, @breakout_tick_ms), 1)
        needed = max(trunc(@breakout_share * duration / @breakout_tick_ms), 1)
        direction = Enum.random(@directions)

        breakout = %{direction: direction, ticks: ticks, base: needed, needed: needed, done: 0, wrong: 0, keys: 0, held: nil, gen: 0}
        {Map.put(info, :stun_breakout, breakout), packets ++ [direction_packet(direction)]}

      {:removed, %{cc_state: @stun}, _reason}, {info, packets} ->
        {Map.delete(info, :stun_breakout), packets}

      _event, acc ->
        acc
    end)
  end

  defp direction_packet(direction) do
    packet = %BezgelorProtocol.Packets.World.ServerCCStateStunDirection{direction: direction}
    {:ok, writer} = packet.__struct__.write(packet, PacketWriter.new())
    {:to_player, packet.__struct__.opcode(), PacketWriter.to_binary(writer)}
  end

  @doc """
  ClientCCStateStunUpdate: the stunned player's direction keys (`keys`, a bit per
  direction) changed. Counts the press (or the wrong key) and breaks the stun
  once enough. `{info, outbound, changes}`; the breakout's `held` tells the zone
  to tick again in #{@breakout_tick_ms} ms.
  """
  @spec stun_keys(map(), non_neg_integer(), non_neg_integer(), integer()) :: {map(), outbound(), map()}
  def stun_keys(info, guid, keys, now) do
    case Map.get(info, :stun_breakout) do
      nil ->
        {info, [], %{}}

      b ->
        b = credit_held(b, now)
        right = (keys &&& b.direction) != 0
        b = if (keys &&& Bitwise.bnot(b.direction)) != 0, do: wrong_key(b), else: b

        b =
          cond do
            right and b.held == nil -> %{b | done: b.done + 1, held: now, gen: b.gen + 1}
            right -> b
            true -> %{b | held: nil}
          end

        check_breakout(Map.put(info, :stun_breakout, %{b | keys: keys}), guid)
    end
  end

  @doc "A breakout tick: a direction still held counts the time it was held."
  @spec stun_tick(map(), non_neg_integer(), non_neg_integer(), integer()) :: {map(), outbound(), map()}
  def stun_tick(info, guid, gen, now) do
    case Map.get(info, :stun_breakout) do
      %{held: held, gen: ^gen} = b when held != nil ->
        check_breakout(Map.put(info, :stun_breakout, credit_held(b, now)), guid)

      _ ->
        {info, [], %{}}
    end
  end

  defp credit_held(%{held: nil} = b, _now), do: b

  defp credit_held(%{held: held} = b, now) do
    ticks = div(now - held, @breakout_tick_ms)
    %{b | done: b.done + ticks, held: held + ticks * @breakout_tick_ms}
  end

  defp wrong_key(b) do
    wrong = min(b.wrong + 1, b.ticks)
    %{b | wrong: wrong, needed: trunc(b.base * (b.ticks - wrong) / b.ticks)}
  end

  defp check_breakout(%{stun_breakout: %{done: done, needed: needed}} = info, guid) when done >= needed do
    Logger.debug("[Auras] #{guid} broke out of its stun (#{done}/#{needed})")
    {info, outbound, changes} = remove(Map.delete(info, :stun_breakout), guid, &(Map.get(&1, :cc_state) == @stun), :broken)
    {opcode, bin} = BezgelorWorld.Spell.AuraPackets.cc_break_log(guid, @stun)
    {info, outbound ++ [{:to_all, opcode, bin}], changes}
  end

  defp check_breakout(info, _guid), do: {info, [], %{}}

  @doc "The ActionBarShortcutSet an ActionBarSet aura shows in ShortcutSet slot `slot`, or nil."
  @spec shown_bar(map() | nil, non_neg_integer()) :: non_neg_integer() | nil
  def shown_bar(info, slot) do
    Enum.find_value(Map.values(auras(info || %{})), fn
      %{action_bar: %{shortcut_set: ^slot, set_id: id}} -> id
      _ -> nil
    end)
  end

  defp action_bar_event(_info, guid, {:added, %{action_bar: bar}}),
    do: action_bar(guid, bar.shortcut_set, bar.set_id)

  # The slot goes back to a bar another source still shows there (another aura's, the bot bar),
  # else it is hidden.
  defp action_bar_event(info, guid, {:removed, %{action_bar: %{shortcut_set: slot}}, _}),
    do:
      action_bar(
        guid,
        slot,
        shown_bar(info, slot) || BezgelorWorld.Zone.Pets.shown_bar(info, slot) || 0
      )

  defp action_bar_event(_info, _guid, _event), do: nil

  @doc """
  ServerShowActionBar (0x016C) to the player: show ActionBarShortcutSet `set_id` in
  `shortcut_set` (ActionSetLib.CodeEnumShortcutSet), or hide that bar with set 0.
  """
  @spec action_bar(non_neg_integer(), non_neg_integer(), non_neg_integer()) ::
          {:to_player, atom(), binary()}
  def action_bar(guid, shortcut_set, set_id) do
    {:ok, writer} =
      ServerShowActionBar.write(
        %ServerShowActionBar{shortcut_set: shortcut_set, shortcut_set_id: set_id, unit_id: guid},
        PacketWriter.new()
      )

    {:to_player, ServerShowActionBar.opcode(), PacketWriter.to_binary(writer)}
  end

  @doc "ServerEntityCCTetherUnit to the tethered player: the unit its Tether is measured from."
  @spec tether_unit(non_neg_integer()) :: {:to_player, atom(), binary()}
  def tether_unit(anchor) do
    {:ok, writer} =
      ServerEntityCCTetherUnit.write(
        %ServerEntityCCTetherUnit{unit_id: anchor},
        PacketWriter.new()
      )

    {:to_player, ServerEntityCCTetherUnit.opcode(), PacketWriter.to_binary(writer)}
  end
end
