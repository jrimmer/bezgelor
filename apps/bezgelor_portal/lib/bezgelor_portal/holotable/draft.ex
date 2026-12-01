defmodule BezgelorPortal.Holotable.Draft do
  @moduledoc """
  A change file being written on a Holotable page: a plain document
  (`BezgelorData.Holotable`) that the page keeps in the browser. Nothing is
  stored on the server.

  Each action works on what the page shows (the server's configuration with the
  draft applied) and leaves the draft small: editing something the draft added
  changes the addition, editing something twice keeps one change with the first
  `was`, and removing an addition drops it.

  A target is `{kind, entry}`: `"spawn"` or `"door"` and the instance-file entry
  as shown.
  """

  alias BezgelorData.Holotable

  @type target :: {String.t(), map()}

  @spec new(String.t()) :: map()
  def new(slug) do
    %{
      "format" => Holotable.format(),
      "version" => Holotable.version(),
      "instance" => slug,
      "title" => "",
      "videos" => [],
      "changes" => []
    }
  end

  def empty?(draft), do: draft["changes"] == [] and draft["title"] == "" and draft["videos"] == []

  @doc """
  A document from its text, for this instance. Refused when it is not a change
  file or any change is malformed; a change that merely no longer applies is
  kept, and the page says why.
  """
  @spec load(String.t(), String.t()) :: {:ok, map()} | {:error, String.t()}
  def load(text, slug) do
    with {:ok, doc} <- Holotable.decode(text),
         true <- doc["instance"] == slug || {:error, "it is for #{inspect(doc["instance"])}"},
         true <- is_binary(doc["title"] || "") || {:error, "its title is not text"},
         [] <- malformed(doc) do
      {:ok, Map.merge(new(slug), Map.take(doc, ~w(title videos changes)))}
    else
      {:error, reason} -> {:error, reason}
      [problem | _] -> {:error, problem}
    end
  end

  defp malformed(doc) do
    videos = Holotable.videos(doc)

    cond do
      not is_list(doc["videos"] || []) or map_size(videos) != length(doc["videos"] || []) ->
        ["every video needs an id and an https link"]

      length(doc["changes"]) > Holotable.settings()["limits"]["changes"] ->
        ["it has too many changes"]

      true ->
        doc["changes"]
        |> Enum.with_index(1)
        |> Enum.flat_map(fn {change, number} ->
          Enum.map(Holotable.change_problems(change, videos), &"change #{number}: #{&1}")
        end)
    end
  end

  @doc "The change that made or last altered a shown entry, as its index, or nil."
  @spec change_for(map(), target()) :: non_neg_integer() | nil
  def change_for(draft, {kind, entry}),
    do:
      Enum.find_index(
        draft["changes"],
        &(&1["op"] in ~w(add update) and &1["kind"] == kind and produces?(&1, entry))
      )

  defp produces?(%{"kind" => "spawn", "id" => id}, entry), do: entry["id"] == id

  defp produces?(%{"kind" => "door"} = change, entry) do
    after_change = Map.merge(change["was"] || %{}, change["set"] || %{})
    # A door the draft places without a height is shown with one filled in: compare it flat.
    after_change["creature_id"] == entry["creature_id"] and
      flat(after_change["position"]) == flat(entry["position"])
  end

  defp flat([x, _, z]), do: {x / 1, z / 1}
  defp flat(_), do: nil

  @doc "A new spawn or door. `set` holds its fields, position included."
  @spec add(map(), String.t(), map(), non_neg_integer(), map()) :: map()
  def add(draft, kind, set, level_id, evidence) do
    change = %{
      "op" => "add",
      "kind" => kind,
      "set" => set,
      "map_zone_id" => level_id,
      "evidence" => evidence
    }

    change = if kind == "spawn", do: Map.put(change, "id", new_id(draft)), else: change
    append(draft, change)
  end

  @doc "Change fields of a shown entry."
  @spec edit(map(), target(), map(), non_neg_integer(), map()) :: map()
  def edit(draft, {kind, entry} = target, set, level_id, evidence) do
    set = Map.reject(set, fn {field, value} -> same?(entry[field], value) end)

    case {set, change_for(draft, target)} do
      {empty, _} when map_size(empty) == 0 ->
        draft

      {_, nil} ->
        was =
          Map.new(Map.keys(set), &{&1, entry[&1]})
          |> Map.merge(identity(kind, entry))

        change = %{
          "op" => "update",
          "kind" => kind,
          "was" => was,
          "set" => set,
          "map_zone_id" => level_id,
          "evidence" => evidence
        }

        change = if kind == "spawn", do: Map.put(change, "id", entry["id"]), else: change
        append(draft, change)

      {_, index} ->
        update_at(draft, index, fn
          %{"op" => "add"} = change ->
            %{change | "set" => Map.merge(change["set"], set), "evidence" => evidence}
            |> Map.put("map_zone_id", level_id)

          %{"op" => "update"} = change ->
            # Fields new to this change record what they were before the draft touched them.
            was = Map.merge(Map.new(Map.keys(set), &{&1, entry[&1]}), change["was"])

            merged =
              Map.reject(Map.merge(change["set"], set), fn {field, value} ->
                same?(was[field], value)
              end)

            if merged == %{},
              do: nil,
              else:
                Map.merge(change, %{
                  "was" => was,
                  "set" => merged,
                  "evidence" => evidence,
                  "map_zone_id" => level_id
                })
        end)
    end
  end

  @doc "Remove a shown entry."
  @spec remove(map(), target(), map()) :: map()
  def remove(draft, {kind, entry} = target, evidence) do
    draft = drop_confirmations(draft, target)

    case change_for(draft, target) do
      nil ->
        append(draft, removal(kind, entry["id"], identity(kind, entry), evidence))

      index ->
        update_at(draft, index, fn
          %{"op" => "add"} ->
            nil

          %{"op" => "update"} = change ->
            removal(
              kind,
              change["id"],
              Map.take(change["was"], ~w(creature_id position)) |> with_position(kind, entry),
              evidence
            )
        end)
    end
  end

  # An update that did not move the entry has no old position: it is where it stands.
  defp with_position(was, kind, entry), do: Map.merge(identity(kind, entry), was)

  defp removal(kind, id, was, evidence) do
    change = %{"op" => "remove", "kind" => kind, "was" => was, "evidence" => evidence}
    if kind == "spawn", do: Map.put(change, "id", id), else: change
  end

  @doc "Say that a shown entry does stand where the server puts it (once per entry; not for the draft's own)."
  @spec confirm(map(), target(), map()) :: map()
  def confirm(draft, {kind, entry} = target, evidence) do
    if change_for(draft, target) do
      draft
    else
      change = %{
        "op" => "confirm",
        "kind" => kind,
        "was" => identity(kind, entry),
        "evidence" => evidence
      }

      change = if kind == "spawn", do: Map.put(change, "id", entry["id"]), else: change
      draft |> drop_confirmations(target) |> append(change)
    end
  end

  defp drop_confirmations(draft, {kind, entry}) do
    Map.update!(draft, "changes", fn changes ->
      Enum.reject(changes, fn change ->
        change["op"] == "confirm" and change["kind"] == kind and
          if(kind == "spawn",
            do: change["id"] == entry["id"],
            else: change["was"] == identity(kind, entry)
          )
      end)
    end)
  end

  @doc "Words pinned to a place on a level, or to a target key such as `objective:321`."
  @spec note(map(), String.t() | nil, [number()] | nil, non_neg_integer() | nil, map()) :: map()
  def note(draft, target, position, level_id, evidence) do
    change =
      %{
        "op" => "note",
        "target" => target,
        "position" => position,
        "map_zone_id" => level_id,
        "evidence" => evidence
      }
      |> Map.reject(fn {_, value} -> is_nil(value) end)

    append(draft, change)
  end

  def undo(draft, index), do: update_at(draft, index, fn _ -> nil end)

  @doc "Give the placement of change `index` a typed height."
  @spec set_height(map(), non_neg_integer(), number()) :: map()
  def set_height(draft, index, y) do
    update_at(draft, index, fn
      %{"set" => %{"position" => [x, _, z]}} = change ->
        change
        |> put_in(["set", "position"], [x, y, z])
        |> Map.update!(
          "evidence",
          &(&1 |> Map.put("height_source", "typed") |> Map.delete("height_from_m"))
        )

      change ->
        change
    end)
  end

  # The fields that name a shown entry in `was`: a door has no id.
  defp identity("spawn", entry), do: %{"position" => entry["position"]}
  defp identity("door", entry), do: Map.take(entry, ~w(creature_id position))

  defp same?(a, b) when is_number(a) and is_number(b), do: a == b

  defp same?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {x, y} -> same?(x, y) end)

  defp same?(a, b), do: a == b

  defp append(draft, change), do: Map.update!(draft, "changes", &(&1 ++ [change]))

  defp update_at(draft, index, fun) do
    Map.update!(draft, "changes", fn changes ->
      changes
      |> Enum.with_index()
      |> Enum.flat_map(fn
        {change, ^index} -> List.wrap(fun.(change))
        {change, _} -> [change]
      end)
    end)
  end

  # "ht-<random>-<n>": unique across drafts, so two proposals never name a spawn alike.
  defp new_id(draft) do
    code = :crypto.strong_rand_bytes(5) |> Base.encode32(case: :lower, padding: false)
    "ht-#{code}-#{length(draft["changes"]) + 1}"
  end

  @doc "The file name the draft is downloaded and proposed as: the day and a code from its content."
  @spec file_name(map(), Date.t()) :: String.t()
  def file_name(draft, date \\ Date.utc_today()) do
    code =
      :crypto.hash(:sha256, Jason.encode!(draft))
      |> binary_part(0, 4)
      |> Base.encode16(case: :lower)

    "#{Date.to_iso8601(date)}-#{code}.json"
  end

  @doc "The document as its file's text."
  def encode(draft), do: Jason.encode!(draft, pretty: true) <> "\n"
end
