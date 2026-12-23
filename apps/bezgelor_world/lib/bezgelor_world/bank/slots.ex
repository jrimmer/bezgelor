defmodule BezgelorWorld.Bank.Slots do
  @moduledoc """
  How many bank bag slots a character has: the free ones, those the store sold to
  its account (ExtraBankSlots, Entitlement 27, account scope) and those the
  character bought with credits (`characters.bank_slots_bought`), ten at most.

  The one count for the bank's locks (`BezgelorWorld.Bank.Access`), for the bank
  window at world entry and after a purchase (reward property 13), and for the
  chat command and the portal (`BezgelorWorld.Services`).
  """

  alias BezgelorDb.CharacterServices
  alias BezgelorProtocol.Packets.World.ServerRewardPropertySet
  alias BezgelorWorld.Bank

  @type t :: %{own: non_neg_integer(), account: non_neg_integer(), total: pos_integer()}

  @doc "A character's slots: `own` bought with credits, `account` from the store, `total` it can use."
  @spec of(integer() | nil) :: t()
  def of(character_id) do
    %{own: own, account: account} =
      (character_id && CharacterServices.bank_slots(character_id, Bank.entitlement())) ||
        %{own: 0, account: 0}

    %{own: own, account: account, total: Bank.bag_slots(own + account)}
  end

  @doc "The packet that tells the client's bank window how many slots are open."
  @spec packet(integer() | nil) :: ServerRewardPropertySet.t()
  def packet(character_id), do: ServerRewardPropertySet.with_bank_slots(of(character_id).total)
end
