defmodule BezgelorWorld.Zone.RentalMountHooks do
  @moduledoc """
  A Provisionary mount licence's buff survives logging out and changing world.

  The licence (item 49854 Velocirex, 49979 Equivar, 74276 Cold-Weather) casts a spell
  that unlocks the rental mount and puts a two-hour Fluff buff on the player (one hour
  for the Cold-Weather licence). Summoning the rental mount needs that buff: the summon
  spells 77358 / 77504 have casterCast Prerequisite 36098, which goes through 36099 to
  36100, "has an active spell of Spell4Group 576". Group 576 (Spell4GroupList 1378) holds
  only the five licence spells in `@spells`.

  Player auras live in the zone's player info and are not saved, so the buff was gone
  after a logout or a world change and the mount answered "Prerequisites not met". This
  module keeps the buff's licence spell and end time on the character
  (`BezgelorDb.CharacterServices.set_rental_mount/3`) when the buff lands, and when the
  player enters a zone with time left it casts the licence's buff-only spell again,
  limited to the time left (`:aura_duration_ms`, `Spell.Caster`), so the client gets the
  buff through the usual ServerSpellGo and the buff ends when the first one would have.
  The unlocking spells are not cast again: that would restart the full time.

  Two zone hooks call it: `aura_applied/2` from the player `:apply_aura` action and
  `entered/2` on every zone entry.
  """

  alias BezgelorDb.CharacterServices

  require Logger

  # Spell4Group 576: "[Rental Mount] Unlock Velocirex/Buff" 77357, "... Velocirex Buff
  # Only" 77501, "Unlock Equivar/Buff" 77503, "... Equivar Buff Only" 77505 and
  # "Unlock Arcterra Mount/Buff" 80223 (each in Spell4GroupList 1378, the only list
  # holding 576).
  @spells [77_357, 77_501, 77_503, 77_505, 80_223]

  # The spell that puts the buff back: the buff-only spell of the same mount. The
  # Cold-Weather licence has none, so its own spell is cast (its mount is already known,
  # so its UnlockMount does nothing more).
  @restore %{77_357 => 77_501, 77_503 => 77_505}

  @effect_fluff 17

  # Less than this left: not worth a cast.
  @min_remaining_ms 1_000

  @doc "The licence spells (Spell4Group 576)."
  @spec spells() :: [pos_integer()]
  def spells, do: @spells

  @doc "The spell cast to put back the buff `spell4_id` gave."
  @spec restore_spell(pos_integer()) :: pos_integer()
  def restore_spell(spell4_id), do: Map.get(@restore, spell4_id, spell4_id)

  @doc "Milliseconds from `now` until `until` (0 when past or nil)."
  @spec remaining_ms(DateTime.t() | nil, DateTime.t()) :: non_neg_integer()
  def remaining_ms(nil, _now), do: 0
  def remaining_ms(until, now), do: max(DateTime.diff(until, now, :millisecond), 0)

  @doc """
  An aura landed on a player (`info` its player info): a licence buff's end time is kept
  on the character.
  """
  @spec aura_applied(map() | nil, map()) :: :ok
  def aura_applied(
        %{character: %{id: character_id}},
        %{spell4_id: spell4_id, type: @effect_fluff} = aura
      )
      when is_integer(character_id) and spell4_id in @spells do
    duration = Map.get(aura, :duration) || 0

    if duration > 0 do
      until = DateTime.add(DateTime.utc_now(), duration, :millisecond)
      _ = CharacterServices.set_rental_mount(character_id, spell4_id, until)

      Logger.info("[RentalMount] licence buff #{spell4_id} until #{DateTime.to_iso8601(until)}",
        character_id: character_id
      )
    end

    :ok
  rescue
    error ->
      Logger.error("[RentalMount] keeping the licence buff failed: #{Exception.message(error)}")
      :ok
  end

  def aura_applied(_info, _aura), do: :ok

  @doc """
  A player entered the zone: if its licence buff has time left, the zone is asked to put
  it back (`{:rental_licence, guid, spell4_id, remaining_ms}`, after the entry, like the
  class passives). Returns `state` unchanged.
  """
  @spec entered(map(), non_neg_integer(), DateTime.t()) :: map()
  def entered(state, guid, now \\ DateTime.utc_now()) do
    with %{character: %{id: character_id}} when is_integer(character_id) <-
           state.player_info[guid],
         %{rental_mount_spell: spell4_id, rental_mount_until: until} when spell4_id in @spells <-
           CharacterServices.get(character_id),
         remaining when remaining >= @min_remaining_ms <- remaining_ms(until, now) do
      Logger.info("[RentalMount] licence buff #{spell4_id} back on, #{remaining} ms left",
        character_id: character_id
      )

      send(self(), {:rental_licence, guid, restore_spell(spell4_id), remaining})
    end

    state
  rescue
    error ->
      Logger.error("[RentalMount] licence buff at zone entry failed: #{Exception.message(error)}")
      state
  end
end
