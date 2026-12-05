defmodule BezgelorWorld.Pvp.WarplotRating do
  @moduledoc """
  Warplot ratings: each war party's team rating and each player's personal Warplot rating (rating type 4 of the
  client's MatchMakingLib.RatingType, in the Warplot season of GameFormula 815 `dataint01`).

  Both move after every match by the Elo formula (the players of the time name it), the team's against the other
  team's rating, a player's against the average personal rating of the players he fought. A war party starts at
  1200 (the 3 February 2014 Warplots feature notes); a player's first personal Warplot rating does too.

  Designed (docs/design/designed-values.md, Warplots): the K factor (32) and the personal rating's start.
  """

  alias BezgelorDb.PvpRatings

  @start 1200
  @k 32
  @type_warplot 4

  @doc "The rating a war party or a player starts at."
  def start, do: @start

  @doc "Elo: the new rating after a result `score` (1 won, 0.5 draw, 0 lost) against `other`."
  @spec update(number(), number(), number()) :: integer()
  def update(rating, other, score) do
    expected = 1 / (1 + :math.pow(10, (other - rating) / 400))
    max(round(rating + @k * (score - expected)), 0)
  end

  @doc "The score of `team` (0 / 1) when `winner` won (a team, or :draw)."
  def score(_team, :draw), do: 0.5
  def score(team, team), do: 1
  def score(_team, _winner), do: 0

  @doc "The Warplot season (GameFormula 815 `dataint01`; 1 when the table is missing)."
  def season do
    case BezgelorData.Store.get_game_formula(815) do
      {:ok, %{dataint01: s}} when is_integer(s) and s > 0 -> s
      _ -> 1
    end
  end

  @doc """
  Every player's personal Warplot rating after a match: `teams` is `%{0 => [character_id], 1 => [...]}`.
  Each rating moves against the other team's average personal rating; wins, losses and draws count up.
  """
  @spec record_players(%{0 => [integer()], 1 => [integer()]}, 0 | 1 | :draw) :: :ok
  def record_players(teams, winner) do
    season = season()
    current = Map.new(for {_t, cids} <- teams, cid <- cids, do: {cid, personal(cid, season)})
    avg = fn cids -> if cids == [], do: @start, else: Enum.sum(Enum.map(cids, &current[&1].rating)) / length(cids) end

    for {team, cids} <- teams, cid <- cids do
      other = avg.(Map.get(teams, 1 - team, []))
      r = current[cid]; s = score(team, winner)

      PvpRatings.put(%{
        character_id: cid, season: season, rating_type: @type_warplot, rating: update(r.rating, other, s),
        wins: r.wins + if(s == 1, do: 1, else: 0), losses: r.losses + if(s == 0, do: 1, else: 0),
        draws: r.draws + if(s == 0.5, do: 1, else: 0)
      })
    end

    :ok
  end

  defp personal(cid, season) do
    Enum.find(PvpRatings.list(cid), &(&1.season == season and &1.rating_type == @type_warplot)) ||
      %{rating: @start, wins: 0, losses: 0, draws: 0}
  end
end
