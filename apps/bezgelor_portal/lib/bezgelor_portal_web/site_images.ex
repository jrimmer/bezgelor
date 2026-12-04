defmodule BezgelorPortalWeb.SiteImages do
  @moduledoc """
  The pictures of the public website. They are not part of the repository: they come from a folder on
  the server, `BEZGELOR_SITE_IMAGES_DIR` (default `$XDG_DATA_HOME/bezgelor/site-images`), and are served
  at `/media/<file>` by `BezgelorPortalWeb.SiteImageController`.

  There is no manifest. A file's name says where it is shown (`docs/design/site-images.md`):

    * `hero-<anything>` : the home page's opening picture. Every file with this prefix is in the
      rotation; each page load shows the next one. A name ending in `-focus-<x>-<y>` (percentages, as
      in `hero-thayd-focus-30-20.webp`) says which point of the picture to keep in view where a wide
      screen or a tablet crops it; without it the point is 72% across, 35% down.
    * `card-races`, `card-classes`, `card-combat`, `card-housing`, `card-paths`, `card-dungeons` : the
      six feature cards of the home page.
    * `band-play` (the "Ready to play" section) and `band-final` (the last call to play).
    * `header` : the page header of the other public pages.

  Each may be `.webp`, `.jpg`, `.jpeg`, `.png` or `.avif`. A missing picture, or a missing folder, is
  not an error: the page keeps its colour gradient in its place.
  """

  @extensions ~w(.webp .jpg .jpeg .png .avif)
  @name ~r/\A[a-z0-9][a-z0-9-]{0,63}\.(webp|jpg|jpeg|png|avif)\z/

  @doc "The folder the pictures are read from."
  @spec dir() :: String.t()
  def dir do
    case String.trim(System.get_env("BEZGELOR_SITE_IMAGES_DIR", "")) do
      "" ->
        data_home =
          System.get_env("XDG_DATA_HOME") || Path.join(System.user_home!(), ".local/share")

        Path.join([data_home, "bezgelor", "site-images"])

      dir ->
        dir
    end
  end

  @doc """
  The address of the picture for `slot` (a name without extension, such as `"card-races"`), or nil
  when the folder has none. The address carries the file's modification time, so a replaced picture
  shows at once although browsers keep pictures for a day.
  """
  @spec url(String.t()) :: String.t() | nil
  def url(slot) do
    Enum.find_value(@extensions, fn ext ->
      file = slot <> ext
      if valid_name?(file), do: url_of(file)
    end)
  end

  @doc "The file names of the home page's opening pictures, in name order."
  @spec heroes() :: [String.t()]
  def heroes do
    case File.ls(dir()) do
      {:ok, files} ->
        files
        |> Enum.filter(&(String.starts_with?(&1, "hero-") and valid_name?(&1)))
        |> Enum.filter(&File.regular?(Path.join(dir(), &1)))
        |> Enum.sort()

      {:error, _} ->
        []
    end
  end

  @typedoc """
  An opening picture: its address, its width over its height (nil when the file's header cannot be
  read) and the point to keep in view, as a CSS background position (nil for the default).
  """
  @type hero :: %{url: String.t(), ratio: {pos_integer(), pos_integer()} | nil, focus: String.t() | nil}

  @doc """
  The opening picture for this page load, or nil when there is none. The pictures take turns, so two
  loads in a row never show the same one while there are at least two.
  """
  @spec hero() :: hero() | nil
  def hero do
    with [_ | _] = files <- heroes(),
         file = Enum.at(files, rem(next_turn(), length(files))),
         url when is_binary(url) <- url_of(file) do
      %{url: url, ratio: dimensions(Path.join(dir(), file)), focus: focus(file)}
    else
      _ -> nil
    end
  end

  @doc """
  The point of a hero picture to keep in view, from a name ending in `-focus-<x>-<y>` (each 0 to 100),
  as a CSS background position; nil when the name does not say.
  """
  @spec focus(String.t()) :: String.t() | nil
  def focus(file) do
    with [_, x, y] <- Regex.run(~r/-focus-(\d{1,3})-(\d{1,3})\z/, Path.rootname(file)),
         {x, y} = {String.to_integer(x), String.to_integer(y)},
         true <- x <= 100 and y <= 100 do
      "#{x}% #{y}%"
    else
      _ -> nil
    end
  end

  @doc """
  The width and height of a WebP, PNG or JPEG picture, read from the start of the file; nil for any
  other file, or one whose header does not say.
  """
  @spec dimensions(String.t()) :: {pos_integer(), pos_integer()} | nil
  def dimensions(path) do
    case File.open(path, [:read, :binary], &IO.binread(&1, 65_536)) do
      {:ok, head} when is_binary(head) -> head |> header_size() |> positive()
      _ -> nil
    end
  end

  defp positive({w, h}) when w > 0 and h > 0, do: {w, h}
  defp positive(_), do: nil

  # WebP: the extended header (VP8X), a lossy frame (VP8) or a lossless one (VP8L).
  defp header_size(<<"RIFF", _::32, "WEBP", "VP8X", _::32, _::32, w::little-24, h::little-24, _::binary>>),
    do: {w + 1, h + 1}

  defp header_size(<<"RIFF", _::32, "WEBP", "VP8 ", _::32, _::24, 0x9D, 0x01, 0x2A, w::little-16, h::little-16, _::binary>>),
    do: {Bitwise.band(w, 0x3FFF), Bitwise.band(h, 0x3FFF)}

  defp header_size(<<"RIFF", _::32, "WEBP", "VP8L", _::32, 0x2F, bits::little-32, _::binary>>),
    do: {Bitwise.band(bits, 0x3FFF) + 1, Bitwise.band(Bitwise.bsr(bits, 14), 0x3FFF) + 1}

  defp header_size(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _::32, "IHDR", w::32, h::32, _::binary>>),
    do: {w, h}

  defp header_size(<<0xFF, 0xD8, rest::binary>>), do: jpeg_size(rest)
  defp header_size(_), do: nil

  # JPEG: walk the segments to the frame header (SOF0 to SOF15, less DHT, JPG and DAC).
  defp jpeg_size(<<0xFF, marker, _len::16, _precision, h::16, w::16, _::binary>>)
       when marker in 0xC0..0xCF and marker not in [0xC4, 0xC8, 0xCC],
       do: {w, h}

  defp jpeg_size(<<0xFF, 0xFF, rest::binary>>), do: jpeg_size(<<0xFF, rest::binary>>)

  defp jpeg_size(<<0xFF, _marker, len::16, rest::binary>>) when len >= 2 do
    case rest do
      <<_::binary-size(len - 2), next::binary>> -> jpeg_size(next)
      _ -> nil
    end
  end

  defp jpeg_size(_), do: nil

  @doc """
  The path of `file` in the folder, when the name follows the convention and the file exists. Anything
  else (another name, a path, a hidden file) is `:error`.
  """
  @spec path(String.t()) :: {:ok, String.t()} | :error
  def path(file) do
    full = Path.join(dir(), file)
    if valid_name?(file) and File.regular?(full), do: {:ok, full}, else: :error
  end

  @doc "The content type of a picture file."
  @spec content_type(String.t()) :: String.t()
  def content_type(file) do
    case Path.extname(file) do
      ".webp" -> "image/webp"
      ".png" -> "image/png"
      ".avif" -> "image/avif"
      _ -> "image/jpeg"
    end
  end

  defp valid_name?(file), do: Regex.match?(@name, file)

  defp url_of(file) do
    case File.stat(Path.join(dir(), file), time: :posix) do
      {:ok, %File.Stat{type: :regular, mtime: mtime}} -> "/media/#{file}?v=#{mtime}"
      _ -> nil
    end
  end

  # One counter for the whole node; it starts at a random place so a restart does not always open on
  # the first picture.
  defp next_turn do
    ref =
      case :persistent_term.get(__MODULE__, nil) do
        nil ->
          ref = :atomics.new(1, signed: false)
          :atomics.put(ref, 1, :rand.uniform(1000))
          :persistent_term.put(__MODULE__, ref)
          ref

        ref ->
          ref
      end

    :atomics.add_get(ref, 1, 1)
  end
end
