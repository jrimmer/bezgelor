defmodule BezgelorData.Fortune do
  @moduledoc """
  The Fortunes card game's data, from `priv/data/fortune.json`: `cards`, the
  AccountItem ids a card can be with their weights (how often each is drawn),
  and `rewards`, the Item2 ids the window lists as possible rewards. A festival
  has its own table under `seasons` (`winterfest`: the common cards and the
  Winterfest series of the AccountItems with a Gacha display). Read once.
  """

  @file_name "fortune.json"

  @doc "`[{account_item_id, weight}]`, of the festival `season` when it has a table."
  @spec cards(atom() | nil) :: [{pos_integer(), pos_integer()}]
  def cards(season \\ nil), do: table(season).cards

  @doc "The Item2 ids the window lists, of the festival `season` when it has a table."
  @spec rewards(atom() | nil) :: [pos_integer()]
  def rewards(season \\ nil), do: table(season).rewards

  defp table(nil), do: data()
  defp table(season), do: Map.get(data().seasons, season, data())

  defp data do
    case :persistent_term.get({__MODULE__, :data}, nil) do
      nil ->
        data = load()
        :persistent_term.put({__MODULE__, :data}, data)
        data

      data ->
        data
    end
  end

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, %{"fortune" => %{}} = json} <- Jason.decode(body) do
      json
      |> Map.fetch!("fortune")
      |> parse()
      |> Map.put(
        :seasons,
        for({name, t} <- get_in(json, ["fortune", "seasons"]) || %{}, into: %{}, do: {String.to_atom(name), parse(t)})
      )
    else
      _ -> %{cards: [], rewards: [], seasons: %{}}
    end
  end

  defp parse(%{"cards" => cards, "rewards" => rewards}) do
    %{
      cards: for({id, w} <- cards, {card, ""} <- [Integer.parse(id)], is_integer(w) and w > 0, do: {card, w}),
      rewards: Enum.filter(rewards, &is_integer/1)
    }
  end
end
