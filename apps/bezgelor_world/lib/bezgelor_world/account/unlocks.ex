defmodule BezgelorWorld.Account.Unlocks do
  @moduledoc """
  Account generic unlocks (NexusForever `GenericUnlockManager`). Every
  GenericUnlockEntry.tbl row is a **dye** (type 1): its `unlockObject` is the
  DyeColorRamp the account may use, in every costume of every character. The
  client builds `GameLib.GetKnownDyes` from the unlocked entries whose ramp has
  flag bit 1 and a met prerequisite (decompiled `GetKnownDyes`, 0x1406f8f90).

  Dyes unlock three ways: a LearnDyeColor spell effect (dye items and quest
  rewards: `dataBits00` is the entry id), a dye item used from the bags
  (ClientItemGenericUnlock: the item's GenericUnlockSet), or the GM command
  `/c dye unlock`. Each sends ServerGenericUnlockAccount (the entry) and
  ServerGenericUnlockResult.

  An account starts with no dyes: the client's table has no default set.
  """

  import Bitwise

  alias BezgelorData.Store
  alias BezgelorDb.GenericUnlocks, as: Db
  alias BezgelorProtocol.Packets.World.{
    ServerGenericUnlockAccount,
    ServerGenericUnlockAccountList,
    ServerGenericUnlockResult
  }

  require Logger

  # GenericUnlockType
  @dye 1
  # DyeColorRamp.flags bit 1: the ramp can be learnt
  @ramp_learnable 2

  @doc "The unlocked entry ids of an account."
  @spec list(integer()) :: [integer()]
  def list(account_id), do: Db.list(account_id)

  @doc "ServerGenericUnlockAccountList for the character list."
  @spec list_packet(integer()) :: ServerGenericUnlockAccountList.t()
  def list_packet(account_id), do: %ServerGenericUnlockAccountList{unlock_ids: list(account_id)}

  @doc """
  Unlock one entry. Packets: the entry and `:granted`; `:already_unlocked`; or
  `:invalid` for an id the table doesn't have.
  """
  @spec unlock(integer(), integer()) :: {:ok | :already | :invalid, [struct()]}
  def unlock(account_id, entry_id) do
    case Store.get_generic_unlock_entry(entry_id) do
      :error ->
        Logger.warning("[Unlock] entry #{entry_id} doesn't exist", account_id: account_id)
        {:invalid, [result(:invalid)]}

      {:ok, _entry} ->
        case Db.unlock(account_id, [entry_id]) do
          [] ->
            {:already, [result(:already_unlocked)]}

          [_] ->
            Logger.info("[Unlock] entry #{entry_id} unlocked", account_id: account_id)
            :telemetry.execute([:bezgelor, :account, :unlock], %{count: 1}, %{entry_id: entry_id})
            unlocked(account_id, [entry_id])
            {:ok, [%ServerGenericUnlockAccount{entry_id: entry_id}, result(:granted)]}
        end
    end
  end

  @doc """
  Unlock the entries of a GenericUnlockSet (an item's `genericUnlockSetId`).
  `:already` when the account had all of them; the entries it did not have are
  sent.
  """
  @spec unlock_set(integer(), integer()) :: {:ok | :already | :invalid, [struct()]}
  def unlock_set(account_id, set_id) do
    case Store.get_generic_unlock_set(set_id) do
      :error ->
        {:invalid, [result(:invalid)]}

      {:ok, set} ->
        entries = for n <- 0..5, id = Map.get(set, :"genericUnlockEntryId0#{n}", 0), id != 0, do: id

        case Db.unlock(account_id, entries) do
          [] ->
            {:already, [result(:already_unlocked)]}

          fresh ->
            unlocked(account_id, fresh)
            {:ok, Enum.map(fresh, &%ServerGenericUnlockAccount{entry_id: &1}) ++ [result(:granted)]}
        end
    end
  end

  @doc "Unlock every entry of a type (1: all dyes). Returns the packets for the new ones."
  @spec unlock_all(integer(), integer()) :: [struct()]
  def unlock_all(account_id, type \\ @dye) do
    ids =
      for e <- Store.list(:generic_unlock_entries), e.genericUnlockTypeEnum == type, do: e.id

    fresh = Db.unlock(account_id, ids)
    unlocked(account_id, fresh)
    Enum.map(fresh, &%ServerGenericUnlockAccount{entry_id: &1})
  end

  # dye.unlocked (a dye entry) or collection.unlocked on the event stream, per new entry.
  defp unlocked(account_id, entry_ids) do
    for id <- entry_ids do
      case Store.get_generic_unlock_entry(id) do
        {:ok, %{genericUnlockTypeEnum: @dye}} ->
          Bezgelor.Events.emit(:dye_unlocked, %{account_id: account_id, character_id: nil, dye_id: id})

        {:ok, entry} ->
          Bezgelor.Events.emit(:collection_unlocked, %{
            account_id: account_id,
            character_id: nil,
            kind: Map.get(entry, :genericUnlockTypeEnum),
            id: id
          })

        _ ->
          :ok
      end
    end

    :ok
  end

  @doc "Take an entry away (admin). The client learns of it at the next login."
  @spec remove(integer(), integer()) :: boolean()
  def remove(account_id, entry_id), do: Db.remove(account_id, entry_id) > 0

  @doc "The DyeColorRamp ids an account may dye with: its unlocked dye entries' ramps that can be learnt."
  @spec known_ramp_ids(integer()) :: MapSet.t()
  def known_ramp_ids(account_id) do
    for id <- list(account_id),
        {:ok, %{genericUnlockTypeEnum: @dye, unlockObject: ramp_id}} <- [Store.get_generic_unlock_entry(id)],
        {:ok, %{flags: flags}} <- [Store.get_dye_color_ramp(ramp_id)],
        (flags &&& @ramp_learnable) != 0,
        into: MapSet.new(),
        do: ramp_id
  end

  @doc """
  Has the account unlocked a dye entry for this ramp, learnable or not (prerequisite 245 reads
  the unlock itself)?
  """
  @spec dye_ramp_known?(integer(), non_neg_integer()) :: boolean()
  def dye_ramp_known?(account_id, ramp_id) do
    Enum.any?(list(account_id), fn id ->
      match?({:ok, %{genericUnlockTypeEnum: @dye, unlockObject: ^ramp_id}}, Store.get_generic_unlock_entry(id))
    end)
  end

  @doc "May the account use this dye ramp? (Ramp 0 is 'no dye'.)"
  @spec dye_unlocked?(integer(), integer()) :: boolean()
  def dye_unlocked?(_account_id, 0), do: true
  def dye_unlocked?(account_id, ramp_id), do: MapSet.member?(known_ramp_ids(account_id), ramp_id)

  @doc "The dye (`GenericUnlockEntry` id) that unlocks a ramp, or nil."
  @spec entry_for_ramp(integer()) :: integer() | nil
  def entry_for_ramp(ramp_id) do
    Enum.find_value(Store.list(:generic_unlock_entries), fn e ->
      if e.genericUnlockTypeEnum == @dye and e.unlockObject == ramp_id, do: e.id
    end)
  end

  defp result(kind), do: %ServerGenericUnlockResult{result: kind}
end
