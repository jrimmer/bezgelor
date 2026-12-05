defmodule BezgelorWorld.Zone.UnstuckHooks do
  @moduledoc """
  The Stuck window's resurrect in the zone (`ClientStuck` action 3, `BezgelorWorld.Recall`): the
  free spell 52577 and its paid variant 53455 kill their caster where it stands. Its death screen
  offers only the Holo-Crypt (in an instance also Exit Instance; `Death.way_out_options/1`), with
  the ordinary auto-release timer behind it.

  The client lets the death be chosen in a fight (its window greys the button out only for the
  cooldown, and the spells' own conditions refuse piloting, a vehicle and a taxi: Spell4Conditions
  19). Here it is refused where `/c stuck` is (`BezgelorWorld.Stuck.check_death/1`: dead, in
  combat, in a battleground, in an instance while anyone in it fights), so it cannot dodge a
  kill. That is checked when the cast is asked for and again when it lands; a hit during the
  10 s cast cancels it, so the free one's cooldown is not spent.
  """

  alias BezgelorWorld.Stuck
  alias BezgelorWorld.Stuck.Chat
  alias BezgelorWorld.Zone.CommandHooks

  @spells [52_577, 53_455]

  @doc "Is `spell4_id` one of the unstuck spells?"
  @spec spell?(term()) :: boolean()
  def spell?(spell4_id), do: spell4_id in @spells

  @doc "The free unstuck spell: the one with a cooldown."
  @spec free_spell() :: pos_integer()
  def free_spell, do: hd(@spells)

  @doc "May player `guid` cast `request`? `:ok` for any cast that is not an unstuck."
  @spec gate(map(), non_neg_integer(), map()) :: :ok | {:error, atom()}
  def gate(state, guid, %{spell4_id: spell4_id} = request) do
    if spell?(spell4_id) or spell?(Map.get(request, :on_cooldown_spell4_id)),
      do: check(state, guid),
      else: :ok
  end

  def gate(_state, _guid, _request), do: :ok

  @doc "The fight rule for `guid` now (`BezgelorWorld.Stuck.check_death/1`)."
  @spec check(map(), non_neg_integer()) :: :ok | {:error, atom()}
  def check(state, guid) do
    Stuck.check_death(%{
      dead?: get_in(state.player_info, [guid, :ghost]) != nil,
      in_combat?: MapSet.member?(state.players_in_combat, guid),
      world_id: state.zone_id,
      any_combat?: MapSet.size(state.players_in_combat) > 0
    })
  end

  @doc """
  The resurrect is refused (or cancelled, `:hit`): the player is told. A refusal when the cast
  has landed also gives back the free spell's cooldown, which the cast started.
  """
  @spec refused(map(), non_neg_integer(), atom(), keyword()) :: map()
  def refused(state, guid, reason, opts \\ []) do
    CommandHooks.say(state, guid, Chat.death_refusal(reason))

    if Keyword.get(opts, :landed, false) do
      update_in(state.player_info[guid], fn
        %{caster: caster} = info ->
          %{info | caster: %{caster | cooldowns: Map.delete(caster.cooldowns, free_spell())}}

        info ->
          info
      end)
    else
      state
    end
  end

  @doc "The cast ids of the unstuck casts a caster has under way."
  @spec pending(struct()) :: [pos_integer()]
  def pending(%{pending: pending}) do
    for {id, %{spell4: %{id: spell4_id}}} <- pending, spell?(spell4_id), do: id
  end
end
