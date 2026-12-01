defmodule BezgelorPortalWeb.HolotableLive.Show do
  @moduledoc """
  One instance on its maps: a level at a time, the server's spawns, doors and
  objectives as layers, the details of the one selected, and the draft of a
  change file (`BezgelorPortal.Holotable.Draft`).

  The draft lives in this page's state and in the browser's storage; the server
  keeps nothing. The `Holotable` JavaScript hook pans, zooms and reports clicks
  on the map; `HolotableDraft` saves and restores the draft.
  """
  use BezgelorPortalWeb, :live_view

  import BezgelorPortalWeb.HolotableLive.Components

  alias BezgelorData.{Holotable, InstanceMaps}
  alias BezgelorPortal.Holotable, as: Pages
  alias BezgelorPortal.Holotable.{Draft, Proposal, Video}

  @layers [spawn: "Spawns", door: "Doors", objective: "Objectives"]
  @evidence %{"seen" => "guess", "note" => "", "height" => ""}
  @adding %{"role" => "", "encounter" => "", "yaw" => "", "opens_on_objective" => ""}

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    case Pages.instance(slug) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Holotable has no map for that.")
         |> push_navigate(to: ~p"/holotable")}

      base ->
        draft = Draft.new(slug)
        page = Pages.preview(base, draft)

        {:ok,
         assign(socket,
           page_title: "Holotable: #{page.name}",
           base: base,
           draft: draft,
           page: page,
           problems: [],
           summary: nil,
           proposal: nil,
           layers: MapSet.new(Keyword.keys(@layers)),
           selected_key: nil,
           level: nil,
           mode: nil,
           evidence: @evidence,
           adding: @adding,
           pick: nil,
           query: "",
           results: [],
           message: nil,
           video: nil,
           at: "",
           playing: MapSet.new()
         )}
    end
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{page: page}} = socket) do
    level =
      Enum.find(page.levels, &(to_string(&1.id) == params["level"])) || List.first(page.levels)

    {:noreply, assign(socket, level: level)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # -- looking ---------------------------------------------------------------------

  @impl true
  def handle_event("layer", %{"layer" => name}, socket) do
    case Enum.find(Keyword.keys(@layers), &(Atom.to_string(&1) == name)) do
      nil ->
        {:noreply, socket}

      layer ->
        layers = socket.assigns.layers

        layers =
          if layer in layers, do: MapSet.delete(layers, layer), else: MapSet.put(layers, layer)

        {:noreply, assign(socket, layers: layers)}
    end
  end

  def handle_event("select", %{"key" => key}, socket) do
    %{page: page, level: level} = socket.assigns

    case Enum.find(page.items, &(&1.key == key)) do
      nil ->
        {:noreply, socket}

      item ->
        socket =
          assign(socket,
            selected_key: item.key,
            mode: nil,
            pick: nil,
            query: "",
            results: [],
            message: nil
          )

        # An objective chosen from the list may be on another level: go there.
        if item.level_id && level && item.level_id != level.id,
          do:
            {:noreply,
             push_patch(socket, to: ~p"/holotable/#{page.slug}?#{%{level: item.level_id}}")},
          else: {:noreply, socket}
    end
  end

  def handle_event("close", _params, socket),
    do: {:noreply, assign(socket, selected_key: nil, mode: nil, message: nil)}

  # -- how you know ------------------------------------------------------------------

  def handle_event("evidence", params, socket),
    do:
      {:noreply,
       assign(socket,
         evidence: Map.merge(socket.assigns.evidence, Map.take(params, Map.keys(@evidence)))
       )}

  def handle_event("adding", params, socket),
    do:
      {:noreply,
       assign(socket,
         adding: Map.merge(socket.assigns.adding, Map.take(params, Map.keys(@adding)))
       )}

  # -- the recording ---------------------------------------------------------------

  def handle_event("video_add", %{"url" => url}, socket) when is_binary(url) do
    case Video.add(socket.assigns.draft, url) do
      {:ok, draft, id} ->
        {:noreply,
         socket
         |> changed(draft, socket.assigns.selected_key)
         |> assign(video: id, at: "", message: nil)}

      {:error, message} ->
        {:noreply, assign(socket, message: message)}
    end
  end

  # Which video the next changes cite ("" for none).
  def handle_event("video_use", %{"id" => id}, socket) do
    known = Holotable.videos(socket.assigns.draft)
    {:noreply, assign(socket, video: if(Map.has_key?(known, id), do: id), at: "")}
  end

  def handle_event("video_remove", %{"id" => id}, socket) do
    case Video.remove(socket.assigns.draft, id) do
      {:ok, draft} ->
        video = if socket.assigns.video == id, do: nil, else: socket.assigns.video

        {:noreply,
         socket
         |> changed(draft, socket.assigns.selected_key)
         |> assign(video: video, message: nil)}

      {:error, message} ->
        {:noreply, assign(socket, message: message)}
    end
  end

  # The player is loaded only when asked for: until then nothing is fetched from YouTube.
  def handle_event("video_load", %{"id" => id}, socket),
    do: {:noreply, assign(socket, playing: MapSet.put(socket.assigns.playing, id), video: id)}

  def handle_event("video_at", %{"at" => at}, socket) when is_binary(at),
    do: {:noreply, assign(socket, at: at)}

  # "Mark at current time": from the player. What is placed next was seen there.
  def handle_event("video_time", %{"id" => id, "seconds" => seconds}, socket)
      when is_number(seconds) do
    if Map.has_key?(Holotable.videos(socket.assigns.draft), id) and seconds >= 0 do
      {:noreply,
       assign(socket,
         video: id,
         at: Video.clock(trunc(seconds)),
         evidence: Map.put(socket.assigns.evidence, "seen", "reference"),
         message: nil
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("video_seek", %{"id" => id, "seconds" => seconds}, socket) do
    case Integer.parse(to_string(seconds)) do
      {seconds, ""} ->
        socket = assign(socket, video: id)
        {:noreply, push_event(socket, "ht:seek", %{id: id, seconds: seconds})}

      _ ->
        {:noreply, socket}
    end
  end

  # -- choosing what to do -----------------------------------------------------------

  def handle_event("mode", %{"mode" => name}, socket) do
    mode =
      case name do
        "spawn" -> {:add, "spawn"}
        "door" -> {:add, "door"}
        "note" -> :note
        "move" -> if editable(socket), do: :move
        _ -> nil
      end

    selected = if mode == :move, do: socket.assigns.selected_key

    {:noreply,
     assign(socket,
       mode: mode,
       selected_key: selected,
       pick: nil,
       query: "",
       results: [],
       message: nil
     )}
  end

  def handle_event("search", %{"q" => query}, socket),
    do:
      {:noreply,
       assign(socket, query: query, results: Pages.search_creatures(query, socket.assigns.base))}

  def handle_event("pick", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.results, fn {found, _} -> to_string(found) == id end) do
      nil -> {:noreply, socket}
      pick -> {:noreply, assign(socket, pick: pick, results: [], query: "", message: nil)}
    end
  end

  # -- changing ------------------------------------------------------------------------

  # A click on the map while placing: `u` and `v` are across the level's image.
  def handle_event("place", %{"u" => u, "v" => v}, socket) when is_number(u) and is_number(v) do
    %{mode: mode, level: level} = socket.assigns

    if mode == nil or level == nil or u < 0 or u > 1 or v < 0 or v > 1 do
      {:noreply, socket}
    else
      {x, z} = InstanceMaps.to_world(level.map, {u, v})
      {:noreply, place(socket, mode, {round2(x), round2(z)})}
    end
  end

  def handle_event("edit", params, socket) do
    with %{} = item <- editable(socket),
         {:ok, set, height} <- edit_set(item, params, socket.assigns.pick),
         {:ok, evidence} <- evidence(socket, item.kind) do
      draft =
        Draft.edit(
          socket.assigns.draft,
          target(item),
          set,
          item.level_id,
          Map.merge(evidence, height)
        )

      {:noreply, socket |> changed(draft, key_after(draft, item)) |> assign(pick: nil)}
    else
      {:error, message} -> {:noreply, assign(socket, message: message)}
      nil -> {:noreply, socket}
    end
  end

  def handle_event(action, _params, socket) when action in ["remove", "confirm"] do
    with %{} = item <- editable(socket),
         {:ok, evidence} <- evidence(socket, item.kind) do
      case action do
        "remove" ->
          {:noreply,
           changed(socket, Draft.remove(socket.assigns.draft, target(item), evidence), nil)}

        # Confirming means looking at what we show: it is never made blind.
        "confirm" ->
          draft =
            Draft.confirm(socket.assigns.draft, target(item), %{
              evidence
              | "layer_hidden" => false
            })

          {:noreply, changed(socket, draft, item.key)}
      end
    else
      {:error, message} -> {:noreply, assign(socket, message: message)}
      nil -> {:noreply, socket}
    end
  end

  def handle_event("note_item", _params, socket) do
    with %{} = item <- selected(socket.assigns),
         {:ok, evidence} <- evidence(socket, :note),
         :ok <- worded(evidence) do
      draft = Draft.note(socket.assigns.draft, item.key, item.position, item.level_id, evidence)
      {:noreply, changed(socket, draft, item.key)}
    else
      {:error, message} -> {:noreply, assign(socket, message: message)}
      nil -> {:noreply, socket}
    end
  end

  def handle_event("undo", %{"index" => index}, socket) do
    case Integer.parse(to_string(index)) do
      {index, ""} -> {:noreply, changed(socket, Draft.undo(socket.assigns.draft, index), nil)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("height", %{"index" => index, "y" => y}, socket) do
    with {index, ""} <- Integer.parse(to_string(index)),
         {:ok, y} when is_number(y) <- number(y) do
      {:noreply,
       changed(
         socket,
         Draft.set_height(socket.assigns.draft, index, y),
         socket.assigns.selected_key
       )}
    else
      _ -> {:noreply, assign(socket, message: "A height is a number.")}
    end
  end

  def handle_event("title", %{"title" => title}, socket) when is_binary(title) do
    draft =
      Map.put(
        socket.assigns.draft,
        "title",
        String.slice(title, 0, Holotable.settings()["limits"]["title"])
      )

    {:noreply, changed(socket, draft, socket.assigns.selected_key)}
  end

  # -- the file --------------------------------------------------------------------------

  # The browser's saved draft, or a file chosen by the reader.
  def handle_event(action, %{"text" => text}, socket)
      when action in ["restore", "load"] and is_binary(text) do
    case Draft.load(text, socket.assigns.page.slug) do
      {:ok, draft} ->
        {:noreply, socket |> changed(draft, nil) |> assign(message: nil)}

      {:error, reason} ->
        what = if action == "restore", do: "The draft saved in this browser", else: "That file"
        {:noreply, assign(socket, message: "#{what} was not loaded: #{reason}.")}
    end
  end

  def handle_event("download", _params, socket) do
    draft = socket.assigns.draft

    {:noreply,
     push_event(socket, "download", %{
       filename: Draft.file_name(draft),
       content: Draft.encode(draft),
       content_type: "application/json"
     })}
  end

  def handle_event("discard", _params, socket) do
    socket = assign(socket, video: nil, at: "", playing: MapSet.new())
    {:noreply, changed(socket, Draft.new(socket.assigns.page.slug), nil)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # -- placing ---------------------------------------------------------------------------

  defp place(socket, {:add, kind}, {x, z}) do
    %{pick: pick, adding: adding, level: level, base: base} = socket.assigns

    with {:ok, id} <- picked(pick),
         {:ok, extras} <- extras(kind, adding),
         {:ok, evidence} <- evidence(socket, if(kind == "door", do: :door, else: :spawn)) do
      {y, height} = height(socket, level.id, {x, z})
      set = Map.merge(%{"creature_id" => pair(base, id), "position" => [x, y, z]}, extras)
      draft = Draft.add(socket.assigns.draft, kind, set, level.id, Map.merge(evidence, height))
      added = List.last(draft["changes"])

      # The mode stays, so several of a kind go down click after click.
      socket |> changed(draft, Pages.change_key(added)) |> assign(message: height_message(height))
    else
      {:error, message} -> assign(socket, message: message)
    end
  end

  defp place(socket, :move, {x, z}) do
    with %{} = item <- editable(socket),
         {:ok, evidence} <- evidence(socket, item.kind) do
      level = socket.assigns.level
      {y, height} = height(socket, level.id, {x, z})
      evidence = Map.merge(evidence, height)

      draft =
        Draft.edit(
          socket.assigns.draft,
          target(item),
          %{"position" => [x, y, z]},
          level.id,
          evidence
        )

      socket
      |> changed(draft, key_after(draft, item))
      |> assign(mode: nil, message: height_message(height))
    else
      {:error, message} -> assign(socket, message: message)
      nil -> assign(socket, mode: nil)
    end
  end

  defp place(socket, :note, {x, z}) do
    with {:ok, evidence} <- evidence(socket, :note),
         :ok <- worded(evidence) do
      level = socket.assigns.level
      {y, _} = height(socket, level.id, {x, z})
      draft = Draft.note(socket.assigns.draft, nil, [x, y, z], level.id, evidence)
      socket |> changed(draft, nil) |> assign(mode: nil, message: nil)
    else
      {:error, message} -> assign(socket, message: message)
    end
  end

  # A typed height, else the nearest known one on the level; never a made-up one.
  defp height(socket, level_id, point) do
    case number(socket.assigns.evidence["height"]) do
      {:ok, y} when is_number(y) ->
        {y, %{"height_source" => "typed"}}

      _ ->
        case Holotable.height_near(socket.assigns.base, level_id, point) do
          {:ok, y, away} -> {y, %{"height_source" => "nearby", "height_from_m" => away}}
          :none -> {nil, %{"height_source" => "none"}}
        end
    end
  end

  defp height_message(%{"height_source" => "none"}),
    do:
      "No known height within reach: type one in the list of changes, or the change cannot be applied."

  defp height_message(%{"height_from_m" => away}) do
    if away > Holotable.settings()["height_check_m"],
      do: "Height borrowed from #{away} m away: check it, or type one read in game."
  end

  defp height_message(_), do: nil

  # What goes with the next change: how the author knows, and the video time if one is chosen.
  defp evidence(socket, kind) do
    %{"seen" => seen, "note" => note} = socket.assigns.evidence
    note = String.trim(note || "")
    limit = Holotable.settings()["limits"]["note"]
    video = socket.assigns.video

    cited =
      case video && Video.seconds(socket.assigns.at) do
        {:ok, nil} -> {:ok, %{"video" => video}}
        {:ok, seconds} -> {:ok, %{"video" => video, "seconds" => seconds}}
        :error -> :error
        nil -> {:ok, %{}}
      end

    cond do
      seen not in ["reference", "guess"] ->
        {:error, "Say whether you saw it or are guessing."}

      String.length(note) > limit ->
        {:error, "A note is at most #{limit} characters."}

      cited == :error ->
        {:error, "A video time looks like 3:34."}

      seen == "reference" and note == "" and video == nil ->
        {:error, "Name your source: a video, or a note saying where you saw it."}

      true ->
        {:ok, cited} = cited

        base =
          Map.merge(cited, %{
            "seen" => seen,
            "layer_hidden" => kind in [:spawn, :door] and kind not in socket.assigns.layers
          })

        {:ok, if(note == "", do: base, else: Map.put(base, "note", note))}
    end
  end

  defp picked({id, _name}), do: {:ok, id}
  defp picked(nil), do: {:error, "Pick a creature first."}

  defp worded(%{"note" => _}), do: :ok
  defp worded(_), do: {:error, "Write the note under “How you know” first."}

  # The optional fields of an addition.
  defp extras("spawn", adding) do
    case number(adding["yaw"]) do
      {:ok, yaw} ->
        {:ok,
         compact(%{
           "role" => blank(adding["role"]),
           "encounter" => blank(adding["encounter"]),
           "yaw" => yaw
         })}

      :error ->
        {:error, "Facing is a number of degrees."}
    end
  end

  defp extras("door", adding) do
    with {:ok, yaw} <- number(adding["yaw"]),
         {:ok, objective} <- integer(adding["opens_on_objective"]) do
      {:ok, compact(%{"yaw" => yaw, "opens_on_objective" => objective})}
    else
      :error -> {:error, "Facing and objective are numbers."}
    end
  end

  # The fields of the edit form that differ from what is shown.
  defp edit_set(item, params, pick) do
    [x, old_y, z] = item.position

    with {:ok, new_x} <- number(params["x"]),
         {:ok, new_y} <- number(params["y"]),
         {:ok, new_z} <- number(params["z"]),
         {:ok, yaw} <- number(params["yaw"]),
         {:ok, objective} <- integer(params["opens_on_objective"]) do
      # A draft placement without a height is drawn at 0, which is not its height.
      old_y = if item.needs_height, do: nil, else: old_y
      position = [new_x || x, new_y || old_y, new_z || z]

      fields =
        case item.kind do
          :spawn ->
            %{
              "role" => blank(params["role"]),
              "encounter" => blank(params["encounter"]),
              "yaw" => yaw
            }

          :door ->
            %{"yaw" => yaw, "opens_on_objective" => objective}
        end

      # Untouched and absent stays absent.
      fields =
        Map.reject(fields, fn {field, value} -> is_nil(value) and is_nil(item.entry[field]) end)

      moved? = not same_position?(position, [x, old_y, z])
      fields = if moved?, do: Map.put(fields, "position", position), else: fields

      fields =
        case pick do
          {id, _} -> Map.put(fields, "creature_id", id)
          nil -> fields
        end

      typed? = new_y != nil and (old_y == nil or new_y != old_y)
      {:ok, fields, if(typed?, do: %{"height_source" => "typed"}, else: %{})}
    else
      :error -> {:error, "Positions, facing and objective are numbers."}
    end
  end

  defp same_position?(a, b), do: Enum.all?(Enum.zip(a, b), fn {x, y} -> x == y end)

  # A creature the instance already places comes with its normal and veteran rows.
  defp pair(base, id) do
    Enum.find_value(base["spawns"] || [], id, fn
      %{"creature_id" => %{} = ids} -> if id in Map.values(ids), do: ids
      _ -> nil
    end)
  end

  defp number(nil), do: {:ok, nil}

  defp number(text) when is_binary(text) do
    trimmed = String.trim(text)

    case Float.parse(trimmed) do
      {value, ""} when abs(value) <= 100_000 ->
        {:ok, if(value == trunc(value), do: trunc(value), else: value)}

      _ ->
        if trimmed == "", do: {:ok, nil}, else: :error
    end
  end

  defp number(_), do: :error

  defp integer(text) do
    case number(text) do
      {:ok, value} when is_nil(value) or (is_integer(value) and value > 0) -> {:ok, value}
      _ -> :error
    end
  end

  defp blank(value) when value in [nil, ""], do: nil
  defp blank(value), do: value

  defp compact(map), do: Map.reject(map, fn {_, value} -> is_nil(value) end)

  defp round2(value), do: Float.round(value / 1, 2)

  # -- state -----------------------------------------------------------------------------

  # Every change goes through here: redraw, check, and have the browser keep it.
  defp changed(socket, draft, selected_key) do
    base = socket.assigns.base
    page = Pages.preview(base, draft)
    problems = if draft["changes"] == [], do: [], else: Holotable.problems(draft, base)
    summary = if draft["changes"] != [] and problems == [], do: Holotable.summary(draft, base)
    proposal = if summary, do: Proposal.link(draft)
    level = socket.assigns.level && Enum.find(page.levels, &(&1.id == socket.assigns.level.id))
    text = if Draft.empty?(draft), do: nil, else: Draft.encode(draft)

    socket
    |> assign(
      draft: draft,
      page: page,
      problems: problems,
      summary: summary,
      proposal: proposal,
      level: level,
      selected_key: selected_key
    )
    |> push_event("ht:draft", %{slug: page.slug, text: text})
  end

  defp selected(%{selected_key: nil}), do: nil
  defp selected(%{page: page, selected_key: key}), do: Enum.find(page.items, &(&1.key == key))

  # The selected spawn or door, unless the draft removes it.
  defp editable(socket) do
    item = selected(socket.assigns)
    if editable_item?(item), do: item
  end

  defp editable_item?(%{kind: kind, state: state}),
    do: kind in [:spawn, :door] and state != :removed

  defp editable_item?(_), do: false

  defp target(item), do: {Atom.to_string(item.kind), item.entry}

  # A moved door gets a new key: find it through the change that now makes it.
  defp key_after(draft, %{kind: :door} = item) do
    case Enum.find(
           Enum.reverse(draft["changes"]),
           &(&1["kind"] == "door" and &1["op"] in ~w(add update))
         ) do
      nil -> item.key
      change -> Pages.change_key(change)
    end
  end

  defp key_after(_draft, item), do: item.key

  # -- page ------------------------------------------------------------------------------

  @impl true
  def render(assigns) do
    selected = selected(assigns)

    assigns =
      assign(assigns,
        layer_names: @layers,
        shown: shown(assigns.page, assigns.level, assigns.layers),
        unknown: unknown(assigns.page, assigns.level),
        selected: selected,
        editable: editable_item?(selected)
      )

    ~H"""
    <div id="ht-page" class="ht-page space-y-3" phx-hook="HolotableDraft" data-slug={@page.slug}>
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <h1 class="text-2xl font-bold">{@page.name}</h1>
        <.link navigate={~p"/holotable"} class="link">All instances</.link>
      </div>

      <nav
        :if={length(@page.levels) > 1}
        id="ht-levels"
        aria-label="Map levels"
        class="flex flex-wrap gap-1"
      >
        <.link
          :for={level <- @page.levels}
          patch={~p"/holotable/#{@page.slug}?#{%{level: level.id}}"}
          class={["btn btn-xs", if(@level.id == level.id, do: "btn-primary", else: "btn-ghost")]}
          aria-current={if @level.id == level.id, do: "true"}
        >
          {level.name}
        </.link>
      </nav>

      <div class="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
        <label :for={{layer, label} <- @layer_names} class="flex items-center gap-1">
          <input
            type="checkbox"
            class="checkbox checkbox-xs"
            id={"ht-layer-#{layer}"}
            checked={layer in @layers}
            phx-click="layer"
            phx-value-layer={layer}
          />
          {label}
        </label>
        <.legend />
      </div>

      <div class="grid gap-4 lg:grid-cols-[minmax(0,1fr)_24rem]">
        <div class="space-y-2">
          <p :if={@level && !@level.image?} id="ht-no-image" class="alert alert-warning text-sm">
            This level's map image has not been extracted on this server
            (<code>tools/extract/extract_maps.py</code>). Positions are drawn on a plain grid.
          </p>
          <p :if={!@level} id="ht-no-level" class="alert alert-warning text-sm">
            The client has no map for this instance.
          </p>
          <p :if={@mode} id="ht-mode" class="alert alert-info text-sm">
            {mode_text(@mode, @pick)}
            <button type="button" class="btn btn-xs" phx-click="mode" phx-value-mode="none">
              Done
            </button>
          </p>

          <div
            :if={@level}
            id="ht-map"
            class={["ht-map", @mode && "ht-placing"]}
            phx-hook="Holotable"
            data-level={@level.id}
            data-placing={to_string(@mode != nil)}
          >
            <div class={["ht-stage", !@level.image? && "ht-grid"]} data-ht-stage>
              <img
                :if={@level.image?}
                src={~p"/holotable/maps/#{@level.folder <> ".png"}"}
                alt={"Map of #{@level.name}"}
                draggable="false"
              />
              <.marker
                :for={item <- @shown}
                item={item}
                selected={@selected != nil && @selected.key == item.key}
              />
            </div>
            <button type="button" class="btn btn-xs ht-reset" data-ht-reset>Reset view</button>
          </div>

          <p :if={@level} id="ht-count" class="text-sm text-base-content/70">
            {length(@shown)} shown on {@level.name}<span :if={@unknown > 0}>; {@unknown} of this map's are here
              because their level is unknown</span>. Scroll or pinch to zoom, drag to move.
          </p>
        </div>

        <aside class="space-y-4">
          <p :if={@message} id="ht-message" class="alert alert-warning text-sm" role="status">
            {@message}
          </p>
          <.detail
            selected={@selected}
            editable={@editable}
            page={@page}
            pick={@pick}
            query={@query}
            results={@results}
            mode={@mode}
          />
          <.video_panel videos={@draft["videos"]} video={@video} playing={@playing} />
          <.how_you_know evidence={@evidence} video={@video} at={@at} />
          <.add_panel
            mode={@mode}
            adding={@adding}
            pick={@pick}
            query={@query}
            results={@results}
            page={@page}
          />
          <.draft_panel
            draft={@draft}
            base={@base}
            problems={@problems}
            summary={@summary}
            proposal={@proposal}
          />
          <.objectives objectives={@page.objectives} />
        </aside>
      </div>
    </div>
    """
  end

  defp shown(_page, nil, _layers), do: []

  # What the draft touches stays in view when its layer is off: it is yours.
  defp shown(page, level, layers),
    do:
      Enum.filter(
        page.items,
        &(&1.level_id == level.id and (&1.kind in layers or &1.state in [:draft, :removed]))
      )

  defp unknown(_page, nil), do: 0

  defp unknown(page, level),
    do: Enum.count(page.items, &(&1.level_id == level.id and &1.unknown_level))

  defp mode_text({:add, kind}, nil), do: "Adding a #{kind}: pick a creature, then click the map."

  defp mode_text({:add, kind}, {_, name}),
    do: "Adding a #{kind} (#{name}): click the map where it stands."

  defp mode_text(:move, _), do: "Click the map where it should stand."
  defp mode_text(:note, _), do: "Click the map where the note belongs."
end
