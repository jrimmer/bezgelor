defmodule BezgelorWorld.Scripts.Winterfest.ShopTillYouDrop do
  @moduledoc """
  The Shop Till You Drop station of the SuperMall (world 3094, public event 679): "Gather as many heavy
  to light gifts as you can carry and put them in the drop-off chest when you can't carry anymore"
  (4601, 80 banked), with "Shop till you drop as fast as you can" (4602, 250 s, beside it and done with
  it). The station opens with its gather objective (4603, "in front of the Shop 'Til You Drop store").

  The client's rows give the station's units and its spells: the gifts are Creature2 68832 "Tiny
  Trinket" (light), 68833 "Natural Novelty" (normal) and 68834 "Heavy Hardware" (heavy), the rows the
  objectives are filed under ("PE679 W3094 - Shop/Drop PO4587"); the drop-off chest is 68855 ("Drop-Off
  Chest - PO4587 Shop/Drop", whose own spell 80171 takes the load's spells off and heals the shopper);
  the speed-boost unit is 68923 and the gather marker 68604. The slow is the client's own: spells 77924
  "Tiny Trinket - Light Slow/Snare", 77926 "Natural Novelty - Normal Slow/Snare" and 77927 "Heavy
  Hardware - Heavy Slow/Snare", with the load's hazard levels 77907 to 77911 ("Light Load" to "Over
  Burdened", a 0.95, 0.9, 0.85, 0.8 multiplier of movement speed). Spell4 80273 "Speed Boost Aura" is
  the boost unit's.

  What the client does not say, and what is designed here (`docs/design/designed-values.md`, "The Shop
  Till You Drop station"):

    * a gift weighs by its kind: a Tiny Trinket 1, a Natural Novelty 2, a Heavy Hardware 4;
    * a shopper starts with room for `base_capacity/0` (4) weight, and every gift in hand makes room
      for `capacity_growth/0` (1) more, so the limit grows as the station goes: light gifts always fit,
      heavy ones soon do not, and the chest is the way to make room;
    * the shopper's slow is the client's own load spell for the heaviest gift carried: 77924 for a
      light load, 77926 for a normal one, 77927 for a heavy one; the chest's spell 80171 takes it off;
    * a shopper at the limit cannot pick a gift up;
    * banking credits 4601 once per gift put in the chest.
  """
  use BezgelorWorld.Script, public_event: 679

  alias BezgelorWorld.Script.Context

  @event 679
  @count 4601
  @gather 4603
  @timer 4602

  @light 68_832
  @normal 68_833
  @heavy 68_834
  @chest 68_855
  @speed_boost 68_923

  # The weights of the client's three gifts (designed: a heavy gift weighs four light ones).
  @weights %{@light => 1, @normal => 2, @heavy => 4}
  @default_weight 1
  @gifts [@light, @normal, @heavy]

  # The carry limit and its growth (designed).
  @base_capacity 4
  @capacity_growth 1

  # The activate spells the client's three gifts carry (Spell4 77915 Activate Light, 77917 Activate
  # Normal, 77918 Activate Heavy). The client plays one when its gift is used: the spell's own rows are
  # a proc, a cast and a visual effect row, so it is played for its look and sound
  @pickup %{@light => 77_915, @normal => 77_917, @heavy => 77_918}

  # The client's own load spells and the chest's.
  @slow_light 77_924
  @slow_normal 77_926
  @slow_heavy 77_927
  @slow_spells [@slow_light, @slow_normal, @slow_heavy]
  @bank_spell 80_171

  # The speed-boost unit's aura.
  @speed_boost_spell 80_273

  @doc "The weight of a gift of this Creature2 id (1 for a unit that is not one of the three gifts)."
  def weight(creature_id), do: Map.get(@weights, creature_id, @default_weight)

  @doc "The weight a load of gifts carries."
  def load(gifts), do: gifts |> Enum.map(&weight/1) |> Enum.sum()

  @doc "Room for this much weight with empty hands."
  def base_capacity, do: @base_capacity

  @doc "How much more room each gift in hand makes."
  def capacity_growth, do: @capacity_growth

  @doc "What a shopper can carry with `carried` gifts in hand."
  def capacity(carried), do: @base_capacity + @capacity_growth * length(carried)

  @doc """
  Pick a gift up: `{:carried, gifts}` with it in hand, or `{:full, gifts}` when the load has no room
  for it.
  """
  def carry(carried, gift) do
    if load(carried) + weight(gift) <= capacity(carried),
      do: {:carried, carried ++ [gift]},
      else: {:full, carried}
  end

  @doc """
  The Spell4 a load slows the shopper with: the client's own slow for the heaviest gift carried (77924
  light, 77926 normal, 77927 heavy), or nil with empty hands.
  """
  def slow_spell([]), do: nil

  def slow_spell(carried) do
    carried |> Enum.map(&weight/1) |> Enum.max() |> slow_for_weight()
  end

  defp slow_for_weight(w) when w >= 4, do: @slow_heavy
  defp slow_for_weight(w) when w >= 2, do: @slow_normal
  defp slow_for_weight(_w), do: @slow_light

  @doc "How many gifts a load banks at the chest (one per gift)."
  def banked(carried), do: length(carried)

  @doc "The load left after banking: nothing."
  def after_banking(_carried), do: []

  @doc """
  The spell the client plays when a gift of this Creature2 id is picked up (Spell4 77915/77917/77918,
  the gifts' own activate spells), or nil.
  """
  def pickup_spell(creature_id), do: Map.get(@pickup, creature_id)

  @doc "The drop-off chest's own spell (Spell4 80171: off with the load's spells, and a heal)."
  def bank_spell, do: @bank_spell

  @doc "The client's light load slow (Spell4 77924, Tiny Trinket - Light Slow/Snare)."
  def slow_light, do: @slow_light

  @doc "The client's normal load slow (Spell4 77926, Natural Novelty - Normal Slow/Snare)."
  def slow_normal, do: @slow_normal

  @doc "The client's heavy load slow (Spell4 77927, Heavy Hardware - Heavy Slow/Snare)."
  def slow_heavy, do: @slow_heavy

  @doc "The speed-boost unit's aura (Spell4 80273)."
  def speed_boost_spell, do: @speed_boost_spell

  @doc "The speed-boost unit (Creature2 68923)."
  def speed_boost_unit, do: @speed_boost

  @doc "The drop-off chest (Creature2 68855)."
  def chest, do: @chest

  # What each shopper carries is kept in the script's state, by player guid.
  @impl true
  def on_load(_ctx), do: {[], %{carried: %{}}}

  # A gift picked up: room for it in hand and the load's slow on the shopper. A shopper whose hands are
  # full picks nothing up and is told to bank the load at the chest.
  @impl true
  def on_activate(%{guid: guid}, %{creature_id: cid}, kind, ctx)
      when kind in [:activate, :plain] and cid in @gifts do
    s = Context.state(ctx)

    if station_open?(ctx) do
      carried = Map.get(s.carried, guid, [])

      case carry(carried, cid) do
        {:carried, now} ->
          actions = pickup_actions(guid, cid) ++ slow_actions(guid, carried, now, ctx)
          {actions, %{s | carried: Map.put(s.carried, guid, now)}}

        {:full, _} ->
          :ok
      end
    else
      :ok
    end
  end

  # The drop-off chest banks the load, counts it on 4601 and leaves the shopper unburdened.
  def on_activate(%{guid: guid}, %{creature_id: @chest}, kind, ctx)
      when kind in [:activate, :plain] do
    s = Context.state(ctx)
    carried = Map.get(s.carried, guid, [])
    n = banked(carried)

    if station_open?(ctx) and n > 0 do
      actions = [{:apply_aura, guid, @bank_spell}, {:public_event, :advance, @event, @count, n}]
      {actions, %{s | carried: Map.put(s.carried, guid, after_banking(carried))}}
    else
      :ok
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # A shopper who leaves the zone drops its load.
  @impl true
  def on_remove_from_map(%{guid: guid}, ctx) do
    s = Context.state(ctx)
    {[], %{s | carried: Map.delete(s.carried, guid)}}
  end

  def on_remove_from_map(_entity, _ctx), do: :ok

  # The gift's own activate spell, played on the shopper who picked the gift up: its look and its sound.
  defp pickup_actions(guid, cid) do
    case pickup_spell(cid) do
      nil -> []
      spell -> [{:visual, guid, spell}]
    end
  end

  # -- the load ----------------------------------------------------------------------------

  # The load's slow: the one it no longer carries goes, the new load's own applies.
  defp slow_actions(guid, was, now, ctx) do
    kept = slow_spell(now)

    off =
      for spell <- @slow_spells,
          spell != kept,
          spell == slow_spell(was) or Context.has_aura?(ctx, guid, spell),
          do: {:remove_aura, guid, spell}

    case kept do
      nil -> off
      spell -> off ++ [{:apply_aura, guid, spell}]
    end
  end

  # -- the station -------------------------------------------------------------------------

  # The station's objectives of a running event, by status (nil when the event does not run).
  defp station(ctx) do
    case BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event] do
      %{} = event -> Enum.into(event.objectives, %{}, fn {id, o} -> {id, o.status} end)
      _ -> nil
    end
  end

  # The station is open once its gather objective is done and its count runs.
  defp station_open?(ctx) do
    case station(ctx) do
      %{@count => :active} -> true
      _ -> false
    end
  end

  @doc "The station's count objective (4601)."
  def count_objective, do: @count

  @doc "The station's gather objective (4603)."
  def gather_objective, do: @gather

  @doc "The station's timer (4602)."
  def timer_objective, do: @timer
end
