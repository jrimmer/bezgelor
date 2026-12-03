defmodule BezgelorWorld.Zone.CreatureAbilityRotation do
  @moduledoc """
  An unscripted creature's abilities in a fight: which of its spells it casts
  in place of a swing, and when (`BezgelorWorld.Zone.CreatureCombat`).

  Scripted creatures (bosses, dungeon trash with an encounter block) keep their
  own rotations (`BezgelorWorld.Script.Encounter`). Every other creature had
  only its auto-attack, because the client tables do not say which spells a
  creature casts. The lists come from `BezgelorData.CreatureAbilities` (the
  archived retail ability lists, and designed overrides); the timing here is
  designed (docs/design/designed-values.md, Combat: creatures):

    * each ability first comes up 4 to 8 s after the creature first
      reaches its target, so a pull opens with swings and abilities do not all
      fire together;
    * an ability is not used again for its Spell4 cooldown, and never sooner
      than 10 s, plus up to 3 s at random (a pack does not cast in step);
    * two abilities of one creature are at least 5 s apart;
    * an ability takes the creature's next swing: it is cast only when a
      swing is due, and the next swing waits for the swing interval or the
      ability's cast bar, whichever is longer.

  Of the listed spells, the creature leaves out its auto-attacks, passives
  (`usable?/1`), spells with no effects, and spells another listed spell
  casts through a Proxy effect (those are part of that spell, not an
  ability of their own).
  """

  alias BezgelorData.{CreatureAbilities, Store}
  alias BezgelorWorld.Spell.CastMethod

  @first_use_min_ms 4_000
  @first_use_max_ms 8_000
  @min_cooldown_ms 10_000
  @cooldown_jitter_ms 3_000
  @gap_ms 5_000

  # A Spell4 description that is not a combat ability of its own.
  @not_ability ~r/auto.?attack|\bpassive\b/i

  # Spell4Effects type Proxy (NexusForever SpellEffectType 0x1A): dataBits00 is the
  # proxied Spell4 (a Spell4Base when dataBits08 is 1).
  @effect_proxy 0x1A

  @type ability :: %{
          spell4_id: pos_integer(),
          range: float(),
          stand_ms: non_neg_integer(),
          cooldown_ms: non_neg_integer()
        }

  @doc "The designed timings, for the docs and tests."
  @spec timings() :: map()
  def timings,
    do: %{
      first_use_ms: {@first_use_min_ms, @first_use_max_ms},
      min_cooldown_ms: @min_cooldown_ms,
      cooldown_jitter_ms: @cooldown_jitter_ms,
      gap_ms: @gap_ms
    }

  @doc """
  The abilities a Creature2 casts, from its listed spells
  (`BezgelorData.CreatureAbilities`), without the spells in `swings` (its
  auto-attacks) and those `usable?/1` refuses. [] when it has none.
  """
  @spec for_creature(term(), [pos_integer()]) :: [ability()]
  def for_creature(creature_id, swings) do
    spells =
      creature_id
      |> CreatureAbilities.spell_ids()
      |> Enum.reject(&(&1 in swings))
      |> Enum.flat_map(fn id ->
        case Store.get(:spells, id) do
          {:ok, spell} -> [spell]
          _ -> []
        end
      end)

    effects = Map.new(spells, &{&1.id, Store.get_spell4_effects(&1.id)})
    proxied = proxied(spells, effects)

    for spell <- spells,
        usable?(spell),
        Map.get(effects, spell.id, []) != [],
        not MapSet.member?(proxied, {:spell, spell.id}),
        not MapSet.member?(proxied, {:base, Map.get(spell, :base_spell_id)}),
        do: ability(spell)
  end

  @doc """
  Whether a Spell4 row is a combat ability a creature casts of its own accord:
  not an auto-attack and not a passive (by its developer description).
  """
  @spec usable?(map()) :: boolean()
  def usable?(spell) do
    description = Map.get(spell, :description) || ""
    not Regex.match?(@not_ability, description)
  end

  @doc "An ability entry for a Spell4 row: its range, how long its caster stands for it, its cooldown."
  @spec ability(map()) :: ability()
  def ability(spell) do
    %{
      spell4_id: spell.id,
      range: (Map.get(spell, :max_range) || 0) / 1,
      stand_ms: CastMethod.stand_ms(spell),
      cooldown_ms: max(Map.get(spell, :cooldown) || 0, @min_cooldown_ms)
    }
  end

  # The spells (and bases) the listed spells' Proxy effects cast.
  defp proxied(spells, effects) do
    for spell <- spells,
        effect <- Map.get(effects, spell.id, []),
        Map.get(effect, :effectType) == @effect_proxy,
        proxied = proxy_target(effect),
        proxied != nil,
        into: MapSet.new(),
        do: proxied
  end

  defp proxy_target(effect) do
    case {Map.get(effect, :dataBits08, 0), Map.get(effect, :dataBits00, 0)} do
      {_, 0} -> nil
      {1, base} -> {:base, base}
      {_, id} -> {:spell, id}
    end
  end

  @doc """
  When each ability first comes up in a fight that reaches its target at `now`:
  `%{spell4_id => ready_at}`.
  """
  @spec start([ability()], integer()) :: %{pos_integer() => integer()}
  def start(abilities, now) do
    Map.new(abilities, fn a ->
      {a.spell4_id,
       now + @first_use_min_ms + :rand.uniform(@first_use_max_ms - @first_use_min_ms + 1) - 1}
    end)
  end

  @doc """
  The ability to cast now, or nil: of those whose time has come and that reach
  the target (`edge_distance`, the distance between the two units' edges; an
  ability with no range reaches whatever is in swing reach), the one that has
  waited longest. None within the gap after the last one (`last_at`).
  """
  @spec pick([ability()], map(), integer() | nil, number(), integer()) :: ability() | nil
  def pick(abilities, ready, last_at, edge_distance, now) do
    if is_integer(last_at) and now - last_at < @gap_ms do
      nil
    else
      abilities
      |> Enum.filter(fn a ->
        at = Map.get(ready, a.spell4_id)
        is_integer(at) and at <= now and reaches?(a, edge_distance)
      end)
      |> Enum.min_by(&Map.fetch!(ready, &1.spell4_id), &<=/2, fn -> nil end)
    end
  end

  defp reaches?(%{range: range}, edge_distance) when range > 0, do: edge_distance <= range
  defp reaches?(_ability, _edge_distance), do: true

  @doc "After `ability` is cast at `now`: it comes up again after its cooldown (and the jitter)."
  @spec used(map(), ability(), integer()) :: map()
  def used(ready, ability, now) do
    Map.put(
      ready,
      ability.spell4_id,
      now + ability.cooldown_ms + :rand.uniform(@cooldown_jitter_ms + 1) - 1
    )
  end
end
