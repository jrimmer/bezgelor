defmodule BezgelorProtocol.CustomizationTest do
  @moduledoc """
  A look holding a value its race and sex cannot wear (no CharacterCustomization
  row names it) is kept to one they can, at creation and in the character list,
  so the body keeps its face, skin and ears (BezgelorProtocol.Customization).
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.Characters
  alias BezgelorProtocol.{Customization, PacketReader, PacketWriter}
  alias BezgelorProtocol.Handler.CharacterCreateHandler

  # Aurin (race 4), female (sex 1).
  @aurin 4
  @female 1
  # CharacterCreation 511: Exile Aurin Spellslinger, female, Novice start.
  @aurin_spellslinger 511
  # The labels a creation screen sends for an Aurin woman: Face Style 1, Skin Color 2,
  # Hair Style 3, Hair Color 4, Eye Color 7, Ear Style 10, Jewelry 16, Body Type 25.
  @labels [1, 2, 3, 4, 7, 10, 16, 25]
  # Values a live character was created with: Skin Color 19 and Hair Color 115, which
  # no row of an Aurin woman names (both have 1 to 10).
  @sent [6, 19, 1, 115, 8, 1, 1, 60]
  # The same look with the lowest value of each of the two labels.
  @kept [6, 1, 1, 1, 8, 1, 1, 60]
  # The body slots an Aurin woman's look fills: face 24, skin 25, 26, ears and hair 27
  # and 28, 39, body 70.
  @body_slots [24, 25, 26, 27, 28, 39, 70]

  describe "normalize/4" do
    test "Skin Color 19 and Hair Color 115 become the lowest values an Aurin woman has" do
      assert {@kept, [{2, 19, 1}, {4, 115, 1}]} =
               Customization.normalize(@aurin, @female, @labels, @sent)
    end

    test "a look of values the race and sex have is kept as it is" do
      assert {@kept, []} = Customization.normalize(@aurin, @female, @labels, @kept)
    end

    test "a label with no rows for the race and sex is kept as sent" do
      assert {[6, 999], []} = Customization.normalize(@aurin, @female, [1, 9_999], [6, 999])
    end

    test "the lowest value is the first one the race and sex's rows list for the label" do
      allowed = BezgelorData.Store.customization_values(@aurin, @female)
      assert hd(allowed[2]) == 1 and hd(allowed[4]) == 1
      refute 19 in allowed[2] or 115 in allowed[4]
    end
  end

  describe "visuals/4" do
    test "the values sent leave out the face, the skin and the ears; the kept ones fill every slot" do
      sent = slots(Customization.visuals(@aurin, @female, @labels, @sent))
      kept = slots(Customization.visuals(@aurin, @female, @labels, @kept))

      assert Enum.all?([24, 25, 27], &(&1 not in sent))
      assert kept == @body_slots
    end
  end

  describe "creation" do
    setup do
      realm = ensure_realm()
      Application.put_env(:bezgelor_realm, :realm_id, realm.id)
      {:ok, account: create_account("look")}
    end

    test "a character created with values no row names is stored with values and a full body", %{
      account: account
    } do
      character = create(account, @labels, @sent)

      assert character.appearance.labels == @labels
      assert character.appearance.values == @kept
      assert slots(character.appearance.visuals) == @body_slots
    end

    test "a character created with values the rows name keeps them", %{account: account} do
      character = create(account, @labels, @kept)
      assert character.appearance.values == @kept
      assert slots(character.appearance.visuals) == @body_slots
    end
  end

  describe "repair/1 (run by the character list, see BezgelorWorld.Handler.CharacterListHandlerTest)" do
    setup do
      realm = ensure_realm()
      Application.put_env(:bezgelor_realm, :realm_id, realm.id)
      account = create_account("repair")

      broken_visuals = Customization.visuals(@aurin, @female, @labels, @sent)

      {:ok, character} =
        Characters.create_character(
          account.id,
          character_attrs(
            race: @aurin,
            sex: @female,
            class: 7,
            faction_id: 167,
            realm_id: realm.id
          ),
          %{labels: @labels, values: @sent, bones: [], visuals: broken_visuals}
        )

      {:ok, account: account, character: character}
    end

    test "a stored look with values no row names is saved with the kept values and every body slot",
         %{account: account, character: character} do
      repaired = Customization.repair(character)
      assert repaired.appearance.values == @kept
      assert slots(repaired.appearance.visuals) == @body_slots

      stored = Characters.get_character(account.id, character.id)
      assert stored.appearance.values == @kept
      assert stored.appearance.labels == @labels
      assert slots(stored.appearance.visuals) == @body_slots
    end

    test "repair/1 leaves a character with a wearable look untouched", %{account: account} do
      {:ok, fine} =
        Characters.create_character(
          account.id,
          character_attrs(race: @aurin, sex: @female, class: 7, faction_id: 167),
          %{
            labels: @labels,
            values: @kept,
            bones: [],
            visuals: Customization.visuals(@aurin, @female, @labels, @kept)
          }
        )

      assert Customization.repair(fine) == fine
    end
  end

  defp create(account, labels, values) do
    name =
      "Look" <>
        (System.unique_integer([:positive])
         |> Integer.to_string()
         |> String.replace(~r/\d/, &<<?a + String.to_integer(&1)>>))

    writer =
      PacketWriter.new()
      |> PacketWriter.write_uint32_bits(@aurin_spellslinger)
      |> PacketWriter.write_wide_string(name)
      |> PacketWriter.write_bits(1, 3)
      |> PacketWriter.write_uint32_bits(length(labels))

    writer = Enum.reduce(labels, writer, &PacketWriter.write_uint32_bits(&2, &1))
    writer = Enum.reduce(values, writer, &PacketWriter.write_uint32_bits(&2, &1))

    payload =
      writer
      |> PacketWriter.write_uint32_bits(0)
      |> PacketWriter.flush_bits()
      |> PacketWriter.to_binary()

    {:reply_world_encrypted, :server_character_create, reply, _state} =
      CharacterCreateHandler.handle(payload, %{session_data: %{account_id: account.id}})

    {:ok, id, r} = PacketReader.read_uint64(PacketReader.new(reply))
    {:ok, _world, r} = PacketReader.read_uint32(r)
    {:ok, result, _} = PacketReader.read_bits(r, 6)
    assert result == 3, "creation refused (result #{result})"
    Characters.get_character(account.id, id)
  end

  defp slots(visuals) do
    visuals
    |> Enum.map(fn v -> Map.get(v, :slot) || Map.get(v, "slot") end)
    |> Enum.sort()
  end
end
