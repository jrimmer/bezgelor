defmodule BezgelorData.Fortune do
  @moduledoc """
  The Fortunes card game's data, from `priv/data/fortune.json`: `cards`, the
  AccountItem ids a card can be with their weights (how often each is drawn),
  and `rewards`, the Item2 ids the window lists as possible rewards. Read once.
  """

  @file_name "fortune.json"

  @doc "`[{account_item_id, weight}]`."
  @spec cards() :: [{pos_integer(), pos_integer()}]
  def cards, do: data().cards

  @doc "The Item2 ids the window lists."
  @spec rewards() :: [pos_integer()]
  def rewards, do: data().rewards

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
         {:ok, %{"fortune" => %{"cards" => cards, "rewards" => rewards}}} <- Jason.decode(body) do
      %{
        cards: for({id, w} <- cards, {card, ""} <- [Integer.parse(id)], is_integer(w) and w > 0, do: {card, w}),
        rewards: Enum.filter(rewards, &is_integer/1)
      }
    else
      _ -> %{cards: [], rewards: []}
    end
  end
end
