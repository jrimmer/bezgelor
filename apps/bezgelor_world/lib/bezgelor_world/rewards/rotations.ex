defmodule BezgelorWorld.Rewards.Rotations do
  @moduledoc """
  Reward rotations: the bonus rewards a piece of content (a dungeon, an expedition,
  a battleground) offers for a limited time (`RewardRotationContent`, `RewardRotationItem`,
  `RewardRotationEssence`, `RewardRotationModifier`), shown in the group finder's
  "Bonus Rewards" tab.

  The client asks (`ClientRewardRotationsRequestUpdate`) and the server answers, as retail
  did, with one `ServerRewardRotations` per content type (`RewardRotationContent.contentTypeEnum`)
  and `ServerRewardRotationLockedList` (what the character has already received).

  Each rotation gives every content of its type one essence (reward type 2) and one bonus
  (type 3), and one of them an item (type 1). The schedule is a server table the client does
  not have: `priv/data/reward_rotations.json` holds the rotations retail offered, by content
  type, and they are played in turn. A rotation lasts, as on retail, 1 hour (type 3), 2 hours
  (types 1, dungeons, and 5) or a day (types 2, 4 and 6; the day starts at the 10:00 UTC
  quest reset, `Rewards.RotationEssence`).

  Not done: paying the bonus when the content is completed and locking it for the rotation
  (`ServerRewardRotationLockedAdd`); the locked list stays empty.
  """

  alias BezgelorProtocol.Packets.World.{ServerRewardRotationLockedList, ServerRewardRotations}
  alias BezgelorWorld.Rewards.RotationEssence

  @data_file "reward_rotations.json"
  @hour 3600
  @day 86_400
  @period_s %{1 => 2 * @hour, 3 => @hour, 5 => 2 * @hour}

  @doc "The packets answering a rotation request (every content type, whatever was asked)."
  @spec packets(map(), integer()) :: [struct()]
  def packets(_ctx, _content_type), do: packets_at(DateTime.utc_now())

  @doc false
  @spec packets_at(DateTime.t()) :: [struct()]
  def packets_at(%DateTime{} = now) do
    rotations =
      for {type, list} <- Enum.sort(all()), list != [] do
        %ServerRewardRotations{rotations: offer(type, list, now)}
      end

    rotations ++ [%ServerRewardRotationLockedList{rewards: []}]
  end

  @doc "The rows of content type `type`'s rotation on `now`."
  @spec offer(pos_integer(), [list()], DateTime.t()) :: [map()]
  def offer(type, list, %DateTime{} = now) do
    {index, ends} = period(type, now)
    days = DateTime.diff(ends, now, :millisecond) / (@day * 1000)

    list
    |> Enum.at(rem(index, length(list)))
    |> Enum.with_index()
    |> Enum.map(fn {[content, reward_type, reward], i} ->
      %{
        # Unique per row: the content type, the period, the row.
        rotation_id: type * 10_000_000 + rem(index, 100_000) * 100 + i,
        content_id: content,
        expires_in_days: days,
        reward_type: reward_type,
        reward_id: reward
      }
    end)
  end

  # The period `now` falls in for content type `type`: its number and when it ends.
  defp period(type, now) do
    case Map.get(@period_s, type) do
      nil ->
        day = RotationEssence.quest_day(now)
        {Date.to_gregorian_days(day), DateTime.new!(Date.add(day, 1), ~T[10:00:00], "Etc/UTC")}

      seconds ->
        index = div(DateTime.to_unix(now), seconds)
        {index, DateTime.from_unix!((index + 1) * seconds)}
    end
  end

  @doc "The retail rotations by content type."
  @spec all() :: %{pos_integer() => [list()]}
  def all do
    case :persistent_term.get({__MODULE__, :rotations}, nil) do
      nil ->
        rotations = load()
        :persistent_term.put({__MODULE__, :rotations}, rotations)
        rotations

      rotations ->
        rotations
    end
  end

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @data_file)

    with {:ok, body} <- File.read(path),
         {:ok, %{"rotations" => rotations}} <- Jason.decode(body) do
      Map.new(rotations, fn {type, list} -> {String.to_integer(type), list} end)
    else
      _ -> %{}
    end
  end
end
