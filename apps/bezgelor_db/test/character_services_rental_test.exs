defmodule BezgelorDb.CharacterServicesRentalTest do
  @moduledoc """
  A Provisionary mount licence's buff on the character (`rental_mount_spell`,
  `rental_mount_until`, migration 20261202090000): written, read back and cleared.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.CharacterServices

  @moduletag no_client_data: :database

  test "a new character has no licence buff; set, read back and clear it" do
    {_account, character} = account_with_character()

    assert %{rental_mount_spell: nil, rental_mount_until: nil} =
             CharacterServices.get(character.id)

    until = ~U[2026-12-02 22:15:30.750Z]
    assert :ok = CharacterServices.set_rental_mount(character.id, 77_503, until)

    assert %{rental_mount_spell: 77_503, rental_mount_until: ~U[2026-12-02 22:15:30Z]} =
             CharacterServices.get(character.id)

    assert :ok = CharacterServices.set_rental_mount(character.id, nil, nil)

    assert %{rental_mount_spell: nil, rental_mount_until: nil} =
             CharacterServices.get(character.id)
  end

  test "an unknown character is reported" do
    assert {:error, :not_found} =
             CharacterServices.set_rental_mount(-1, 77_503, DateTime.utc_now())
  end
end
