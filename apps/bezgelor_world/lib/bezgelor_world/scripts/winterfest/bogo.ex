defmodule BezgelorWorld.Scripts.Winterfest.Bogo do
  @moduledoc """
  BOGO, the "Buy One, Get One" Boards store of the SuperMall's public event 679 (Winterfest,
  world 3094): a board of face-down gifts, and ten matching pairs win the station (objective 4475,
  count 10).

  The client's rows give the store: the BOGO Board (Creature2 68959, its proxy Spell4 80372), the
  three kinds of gift (Knickknack 68113 green, Bric-a-brac 68133 blue, Gimcrack 68184 red), the
  match spells of each kind (80217, 78049, 80218) and the mismatch spell (78050).

  What the client does not give, and what is designed here (`docs/design/designed-values.md`,
  "The Winterfest mall stations"):

    * using a gift turns it over; the second gift used is compared with the first;
    * two of a kind are a pair: the client's own match spell of that kind plays and 4475 counts one
      (the definition credits 4475 for the store's script, not for a unit: `credit` names no
      creature, so the script advances it);
    * two of different kinds turn back: the mismatch spell plays and nothing counts;
    * using the same gift twice in a row does nothing (the first is still face down).

  A pair counts through `{:public_event, :advance, ...}`, so the station ends with `succeed_with`
  (4542, the two-minute goal) as the definition says. The board's ten pairs are placed by the
  station's own data (`designed_public_event_stations.json`), not by the run's instance document.
  """

  use BezgelorWorld.Script, map: 3094

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.WinterfestStations

  @event WinterfestStations.event()
  @bogo 4475

  @impl true
  def on_load(_ctx), do: {[], %{turned: nil, pairs: 0}}

  # A gift is used with `ClientActivateUnit` (`:plain`): the client gives the three gift units no
  # activate spell of their own, so there is no `:activate` credit to hear. The board (Creature2
  # 68959) has no interaction rule: the client gives it a proxy spell (80372) but no rule to play.
  @impl true
  def on_activate(player, %{creature_id: creature_id} = unit, :plain, ctx) do
    data = WinterfestStations.station(:bogo)

    case kind_of(data, creature_id) do
      nil -> :ok
      gift -> turn_gift(player, unit, gift, ctx, data)
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  defp kind_of(nil, _creature_id), do: nil

  defp kind_of(data, creature_id) do
    Enum.find_value(data[:gifts] || %{}, fn {kind, id} -> if id == creature_id, do: kind end)
  end

  defp turn_gift(player, unit, kind, ctx, data) do
    state = Context.state(ctx) || %{turned: nil, pairs: 0}

    case state.turned do
      nil ->
        {[], %{state | turned: {unit.guid, kind}}}

      {guid, _kind} when guid == unit.guid ->
        :ok

      {_guid, ^kind} ->
        {[
           {:visual, player.guid, data[:match_spells][kind]},
           {:public_event, :advance, @event, @bogo, 1}
         ], %{state | turned: nil, pairs: state.pairs + 1}}

      {_guid, _other} ->
        {[{:visual, player.guid, data[:mismatch_spell]}], %{state | turned: nil}}
    end
  end

  # The station's goal is done or has run out: the next station of the run starts with a fresh
  # board, so the store keeps no gift turned over.
  @impl true
  def on_public_event_objective(@event, @bogo, status, _count, _ctx)
      when status in [:succeeded, :failed],
      do: {[], %{turned: nil, pairs: 0}}

  def on_public_event_objective(_event, _objective, _status, _count, _ctx), do: :ok
end
