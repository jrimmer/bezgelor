defmodule BezgelorProtocol.Customization do
  @moduledoc """
  A character's look (customization label and value pairs, ClientCharacterCreate)
  kept to values its race and sex can wear.

  The body a player shows is built from the CharacterCustomization rows that match
  its pairs (`BezgelorData.Store.get_item_visuals/3`): for an Aurin woman Skin Color
  (label 2) is in the rows of ItemSlot 24 and 25, Hair Color (label 4) in those of
  27 and 28, Body Type (label 25) in that of 70. A value no row of the race and sex
  names matches nothing, and those slots are left out of the character's visuals.
  Players see it in the world as a body without its face, skin or ears (bug reports
  of a black, faceless character with no ears, and of a bald one).

  Clients do send such values: on 2026-12-03 the live realm held 24 characters of
  every race with one, for example Skin Color 19 where an Aurin woman has 1 to 10,
  Hair Color 115 or 182 where she has 1 to 10, Body Type 101 to 110.
  The creation screen accepts appearance codes typed or pasted in
  (`SetBySliderCodes`); how such a code reaches values outside the table is not
  traced. NexusForever refuses the creation (`CustomisationManager.Validate`,
  CreateFailed); the player then has no way to tell which option is wrong.

  **Designed:** a value outside the race and sex's list is replaced by the lowest
  value the list holds for that label (the first option of the creation screen's
  list), at creation and, for characters stored before, when the character list
  is built. A label with no rows for the race and sex is kept as sent. The bones
  are never changed.
  """

  alias BezgelorData.Store
  alias BezgelorDb.Characters

  require Logger

  @typedoc "A replaced value: `{label, sent, kept}`."
  @type fix :: {non_neg_integer(), non_neg_integer(), non_neg_integer()}

  @doc """
  The values to keep for `labels`/`values` of a race and sex, and the
  replacements made. Values and labels stay in the order given.
  """
  @spec normalize(non_neg_integer(), non_neg_integer(), [non_neg_integer()], [non_neg_integer()]) ::
          {[non_neg_integer()], [fix()]}
  def normalize(race, sex, labels, values) when is_list(labels) and is_list(values) do
    allowed = Store.customization_values(race, sex)

    {kept, fixes} =
      labels
      |> Enum.zip(values)
      |> Enum.map_reduce([], fn {label, value}, fixes ->
        case Map.get(allowed, label) do
          [first | _] = list ->
            if value in list, do: {value, fixes}, else: {first, [{label, value, first} | fixes]}

          _ ->
            {value, fixes}
        end
      end)

    # Values without a label (a longer list than the labels) are kept as they are.
    {kept ++ Enum.drop(values, length(labels)), Enum.reverse(fixes)}
  end

  @doc "The body visuals for a race and sex's pairs (`Store.get_item_visuals/3`)."
  @spec visuals(non_neg_integer(), non_neg_integer(), [non_neg_integer()], [non_neg_integer()]) ::
          [map()]
  def visuals(race, sex, labels, values),
    do: Store.get_item_visuals(race, sex, Enum.zip(labels, values))

  @doc """
  A stored character whose look holds a value its race and sex cannot wear gets
  the replacement values and their visuals, saved; any other character is
  returned as it is. A failed save is logged and the character returned unchanged.
  """
  @spec repair(map()) :: map()
  def repair(%{appearance: %{labels: labels, values: values} = appearance} = character)
      when is_list(labels) and is_list(values) do
    case normalize(character.race, character.sex, labels, values) do
      {_values, []} ->
        character

      {kept, fixes} ->
        visuals = visuals(character.race, character.sex, labels, kept)

        case Characters.update_customization(appearance, %{values: kept, visuals: visuals}) do
          {:ok, updated} ->
            Logger.info(
              "[Customization] Character #{character.id}: values no row names replaced " <>
                "(label, sent, kept): #{inspect(fixes)}"
            )

            %{character | appearance: updated}

          {:error, reason} ->
            Logger.warning(
              "[Customization] Character #{character.id}: repair not saved (#{inspect(reason)})"
            )

            character
        end
    end
  end

  def repair(character), do: character
end
