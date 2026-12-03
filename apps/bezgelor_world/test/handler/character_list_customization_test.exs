defmodule BezgelorWorld.Handler.CharacterListCustomizationTest do
  @moduledoc """
  The character list repairs a stored look holding a value its race and sex cannot
  wear before it is sent (BezgelorProtocol.Customization), so the list and the
  world show the full body.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.Characters
  alias BezgelorProtocol.Customization
  alias BezgelorProtocol.Handler.CharacterListHandler

  # An Aurin woman (race 4, sex 1) created with Skin Color 19 and Hair Color 115:
  # no CharacterCustomization row names either, so the face (ItemSlot 24), the skin
  # (25) and the ears (27) were left out of her body.
  @labels [1, 2, 3, 4, 7, 10, 16, 25]
  @sent [6, 19, 1, 115, 8, 1, 1, 60]
  @kept [6, 1, 1, 1, 8, 1, 1, 60]

  test "the list and the saved row carry the kept values and a full body" do
    realm = ensure_realm()
    Application.put_env(:bezgelor_realm, :realm_id, realm.id)
    account = create_account("look")

    {:ok, character} =
      Characters.create_character(
        account.id,
        character_attrs(race: 4, sex: 1, class: 7, faction_id: 167, realm_id: realm.id),
        %{
          labels: @labels,
          values: @sent,
          bones: [],
          visuals: Customization.visuals(4, 1, @labels, @sent)
        }
      )

    assert {:reply_multi_world_encrypted, packets, _state} =
             CharacterListHandler.handle(<<>>, %{session_data: %{account_id: account.id}})

    assert {:server_character_list, _bytes} = List.keyfind(packets, :server_character_list, 0)

    stored = Characters.get_character(account.id, character.id)
    assert stored.appearance.values == @kept

    assert stored.appearance.visuals |> Enum.map(&(&1["slot"] || &1[:slot])) |> Enum.sort() ==
             [24, 25, 26, 27, 28, 39, 70]
  end
end
