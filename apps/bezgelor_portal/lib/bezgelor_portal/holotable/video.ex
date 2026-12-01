defmodule BezgelorPortal.Holotable.Video do
  @moduledoc """
  The recordings a Holotable draft cites. A YouTube link plays on the page;
  any other `https` link is stored and shown as a link, with times typed by hand.
  """

  alias BezgelorData.Holotable

  @youtube_hosts ~w(youtube.com www.youtube.com m.youtube.com youtube-nocookie.com www.youtube-nocookie.com)

  @doc "The YouTube video id of a link, or nil. Only the eleven characters an id has are accepted."
  @spec youtube_id(String.t()) :: String.t() | nil
  def youtube_id(url) when is_binary(url) do
    with true <- Holotable.https?(url),
         %URI{host: host, path: path, query: query} = URI.parse(url) do
      candidate =
        cond do
          host == "youtu.be" ->
            path && String.trim_leading(path, "/")

          host not in @youtube_hosts ->
            nil

          path == "/watch" ->
            URI.decode_query(query || "")["v"]

          true ->
            with [_, id] <- Regex.run(~r{\A/(?:shorts|live|embed)/([^/]+)\z}, path || ""),
                 do: id,
                 else: (_ -> nil)
        end

      if is_binary(candidate) and Regex.match?(~r/\A[A-Za-z0-9_-]{11}\z/, candidate),
        do: candidate
    else
      _ -> nil
    end
  end

  def youtube_id(_), do: nil

  @doc "A link that opens at a time, where the site is known to take one."
  @spec at(String.t(), non_neg_integer() | nil) :: String.t()
  def at(url, seconds) when is_integer(seconds) do
    case youtube_id(url) do
      nil -> url
      id -> "https://www.youtube.com/watch?v=#{id}&t=#{seconds}s"
    end
  end

  def at(url, _), do: url

  @doc ~S|"3:34" or "214" or "1:02:03" as seconds; nil for nothing; `:error` otherwise.|
  @spec seconds(String.t() | nil) :: {:ok, non_neg_integer() | nil} | :error
  def seconds(nil), do: {:ok, nil}

  def seconds(text) when is_binary(text) do
    text = String.trim(text)

    cond do
      text == "" ->
        {:ok, nil}

      Regex.match?(~r/\A\d{1,6}\z|\A(\d{1,3}:)?\d{1,3}:[0-5]\d\z/, text) ->
        {:ok, text |> String.split(":") |> Enum.reduce(0, &(&2 * 60 + String.to_integer(&1)))}

      true ->
        :error
    end
  end

  def seconds(_), do: :error

  @doc "214 as \"3:34\"."
  def clock(seconds) when is_integer(seconds),
    do: seconds |> Holotable.timestamp() |> String.trim_leading(" at ")

  def clock(_), do: ""

  @doc "The draft with a link added (or found), and its id."
  @spec add(map(), String.t()) :: {:ok, map(), String.t()} | {:error, String.t()}
  def add(draft, url) do
    url = String.trim(url)
    videos = draft["videos"]

    cond do
      found = Enum.find(videos, &(&1["url"] == url)) ->
        {:ok, draft, found["id"]}

      not Holotable.https?(url) ->
        {:error, "A video link starts with https://"}

      length(videos) >= Holotable.settings()["limits"]["videos"] ->
        {:error,
         "A change file cites at most #{Holotable.settings()["limits"]["videos"]} videos."}

      true ->
        taken = MapSet.new(videos, & &1["id"])

        id =
          Stream.iterate(1, &(&1 + 1)) |> Stream.map(&"v#{&1}") |> Enum.find(&(&1 not in taken))

        {:ok, Map.put(draft, "videos", videos ++ [%{"id" => id, "url" => url}]), id}
    end
  end

  @doc "The draft without a video no change cites."
  @spec remove(map(), String.t()) :: {:ok, map()} | {:error, String.t()}
  def remove(draft, id) do
    if Enum.any?(draft["changes"], &(get_in(&1, ["evidence", "video"]) == id)),
      do: {:error, "A change cites that video: undo the change first."},
      else:
        {:ok,
         Map.update!(draft, "videos", fn videos -> Enum.reject(videos, &(&1["id"] == id)) end)}
  end
end
