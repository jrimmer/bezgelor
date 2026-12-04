defmodule BezgelorWorld.Account.LoginTest do
  @moduledoc """
  The character entitlements ServerPlayerCreate carries. Without BaseCurrencyCaps (14) the client
  caps Credits at 50 gold and prints the "can't earn more" loot warning on every wallet update
  above it; without BaseCharacterProgressionCaps (10) it reports a level cap of 20.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.Entitlements
  alias BezgelorProtocol.Packets.World.ServerPlayerCreate
  alias BezgelorWorld.Account.Login

  setup do
    {_account, character} = account_with_character()
    {:ok, character: character}
  end

  test "a character with nothing stored is a full character", %{character: character} do
    assert Login.character_entitlements(character.id) == [{10, 1}, {14, 1}]
  end

  test "stored entitlements are kept beside the full character ones", %{character: character} do
    :ok = Entitlements.set_character(character.id, 27, 3)
    assert Login.character_entitlements(character.id) == [{10, 1}, {14, 1}, {27, 3}]
  end

  test "a stored 0 does not turn a character back into a trial one", %{character: character} do
    :ok = Entitlements.set_character(character.id, 14, 0)
    assert {14, 1} in Login.character_entitlements(character.id)
  end

  test "ServerPlayerCreate carries BaseCurrencyCaps", %{character: character} do
    packet =
      ServerPlayerCreate.from_character(
        character,
        [],
        %{},
        [],
        Login.character_entitlements(character.id)
      )

    assert {14, 1} in packet.entitlements
    assert {10, 1} in packet.entitlements
  end
end
