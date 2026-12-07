defmodule BezgelorWorld.Fortune do
  @moduledoc """
  The Fortunes card game (the Gacha window): a game costs a Fortune Coin
  (account currency 5), deals three cards, and each card the player turns over
  gives its AccountItem; turning the third ends the game.

    * `start/3`: spend the coin and deal the cards, each drawn by weight from
      `BezgelorData.Fortune.cards/0`;
    * `turn/2`: a card not yet turned is turned; the update to send, and the
      card's AccountItem to give;
    * `deliver/2`: an AccountItem's item comes by system mail from
      Phineas T. Rotostar ("Account Item Request"), its account currency is
      added to the account.

  The game lives in the session (`:fortune`, `%{cards, turned}`).
  """

  alias BezgelorData.{Fortune, Store}
  alias BezgelorProtocol.Packets.World.{ServerFortuneCardUpdate, ServerFortuneCards}
  alias BezgelorWorld.Account.Currencies

  @fortune_coin 5
  @rotostar 26_454
  @request_subject 461_265
  @request_body 461_266

  @doc "The window opened: the game in progress (or none), and the rewards it can give."
  def window_packets(game \\ nil) do
    cards =
      case game do
        %{cards: cards, turned: turned} -> %ServerFortuneCards{cards: cards, turned: turned}
        _ -> %ServerFortuneCards{}
      end

    [cards, %BezgelorProtocol.Packets.World.ServerFortuneRewards{items: Fortune.rewards(season())}]
  end

  @doc """
  The character leaves the world with a game unfinished: its unturned cards are
  given (by mail) all the same, since the coin was spent.
  """
  def finish(%{fortune: %{cards: cards, turned: turned}, account_id: account_id, character: %{id: character_id}}) do
    owner = %{account_id: account_id, character_id: character_id}

    for {card, false} <- Enum.zip(cards, turned), do: deliver(owner, card)
    :ok
  end

  def finish(_session_data), do: :ok

  @doc """
  Start a game: `{:ok, game, packets}` (the coin's new balance, the cards), or
  `{:error, reason}` (`:no_cards`, `:insufficient_funds`). `rand` returns a
  float in [0, 1).
  """
  def start(account_id, rand \\ &:rand.uniform/0, spend \\ &Currencies.spend/4) do
    with [_ | _] = pool <- Fortune.cards(season()),
         {:ok, _balance, coin_packets} <- spend.(account_id, @fortune_coin, 1, "fortune") do
      cards = for _ <- 1..3, do: draw(pool, rand)
      {:ok, %{cards: cards, turned: [false, false, false]}, coin_packets ++ [%ServerFortuneCards{cards: cards}]}
    else
      [] -> {:error, :no_cards}
      {:error, reason} -> {:error, reason}
    end
  end

  # Madame Fay's table follows the festival that runs (Winterfest's Fortunes).
  defp season, do: if(BezgelorWorld.LiveEvents.active?(:winterfest), do: :winterfest)

  @doc "Draw one card by weight."
  def draw(pool, rand) do
    roll = rand.() * (pool |> Enum.map(&elem(&1, 1)) |> Enum.sum())

    Enum.reduce_while(pool, roll, fn {card, weight}, left ->
      if left < weight, do: {:halt, {:card, card}}, else: {:cont, left - weight}
    end)
    |> case do
      {:card, card} -> card
      _rounding -> pool |> List.last() |> elem(0)
    end
  end

  @doc """
  Turn card `index` (0-2): `{:ok, game, update, account_item_id}`; the game is
  nil once its last card is turned. `:ignore` without a game, for a card
  already turned or out of range.
  """
  def turn(%{cards: cards, turned: turned} = game, index) when index in 0..2 do
    if Enum.at(turned, index) do
      :ignore
    else
      turned = List.replace_at(turned, index, true)

      if Enum.all?(turned) do
        {:ok, nil, %ServerFortuneCardUpdate{state: 0, turned: [false, false, false]}, Enum.at(cards, index)}
      else
        {:ok, %{game | turned: turned}, %ServerFortuneCardUpdate{state: 3, turned: turned}, Enum.at(cards, index)}
      end
    end
  end

  def turn(_game, _index), do: :ignore

  @doc "Give an AccountItem won from a card: its item by mail, its currency to the account. The packets to send."
  def deliver(%{account_id: account_id, character_id: character_id}, account_item_id) do
    case Store.get_account_item(account_item_id) do
      {:ok, row} ->
        mail(character_id, Map.get(row, :item2Id, 0))
        currency(account_id, Map.get(row, :accountCurrencyEnum, 0), Map.get(row, :accountCurrencyAmount, 0))

      _ ->
        []
    end
  end

  defp mail(character_id, item_id) when is_integer(item_id) and item_id > 0 do
    BezgelorWorld.Mail.send_system(character_id,
      sender: {:creature, @rotostar},
      subject_text_id: @request_subject,
      message_text_id: @request_body,
      items: [{item_id, 1}],
      source: "fortune"
    )
  end

  defp mail(_character_id, _item_id), do: :ok

  defp currency(account_id, currency_id, amount)
       when is_integer(currency_id) and currency_id > 0 and is_integer(amount) and amount > 0 do
    case Currencies.grant(account_id, currency_id, amount, "fortune") do
      {:ok, _balance, packets} -> packets
      _ -> []
    end
  end

  defp currency(_account_id, _currency_id, _amount), do: []
end
