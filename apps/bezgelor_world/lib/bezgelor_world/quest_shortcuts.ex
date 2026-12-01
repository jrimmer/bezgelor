defmodule BezgelorWorld.QuestShortcuts do
  @moduledoc """
  `/c quest ...`: a tester takes a quest, skips its chain, finishes it or starts over, without playing
  the quests before it (the chat handler runs it behind the same permission as the teleport commands,
  `BezgelorWorld.Handler.ClientChatHandler`). NexusForever has a `quest` category too (add, achieve,
  list...); the names here follow it where they mean the same.

    * `add <id or title words>` - give the quest now, whatever its prerequisites, level or faction, through
      the normal accept (tracker, objectives, items, quest abilities). Says what it skipped.
    * `prep <id or title words>` - mark every earlier quest of its chain done, then leave the quest for its
      giver: the real accept is tested. The communicator calls those quests' skipped steps would have rung
      count as heard (some givers wait for one). Says what it completed and where the giver is.
    * `complete <id or title words>` - finish all objectives of a quest you have: ready to hand in.
    * `finish <id or title words>` - hand it in with its rewards.
    * `step <id or title words> <step>` - put the quest at that step (0-based, as the tracker counts):
      given first if needed, the steps before it done, the rest left to play.
    * `reset <id or title words>` - take it out of the log and the history, to take it again.
    * `list` - the active quests with their ids and progress.
    * `info <id or title words>` - its title, level, the level it needs, its zone, its givers and where
      you stand with it (`info/2`, also the Field Kit's quest card).
    * `setup <id or title words> [reset] [level [n]] [prep|add] [go|next]` - several of these in the
      order a tester needs them (`BezgelorWorld.QuestSetup`; the chat handler runs it, since it can
      teleport).

  `perform/3` and `describe/1` are the same change and words for the Field Kit
  (`BezgelorWorld.FieldKit.Requests`).

  The quest is a quest id, or title words searched as `/c tp quest` does (`BezgelorWorld.TeleportShortcuts.resolve_quest/3`):
  several matches give a numbered list that the same command with the number picks from.

  The change itself is made in the player's zone (`BezgelorWorld.Zone.QuestCommands`); this module parses,
  asks and words the reply. `run/3` returns `{:say, lines, session}`.
  """

  alias BezgelorWorld.BugReport.Context
  alias BezgelorWorld.Quest.{Info, Relations}
  alias BezgelorWorld.TeleportShortcuts
  alias BezgelorWorld.Zone.Instance

  @verbs %{
    "add" => :add,
    "prep" => :prep,
    "complete" => :complete,
    "finish" => :finish,
    "reset" => :reset
  }
  @usage "Usage: /c quest add <id or title> | /c quest prep <id or title> | /c quest complete <id or title> | " <>
           "/c quest step <id or title> <step number> | " <>
           "/c quest finish <id or title> | /c quest reset <id or title> | /c quest list | " <>
           "/c quest info <id or title> | /c quest setup <id or title> [reset] [level [n]] [prep|add] [go|next]"

  @accepted 1
  @achieved 2
  @completed 3

  @doc "The usage line."
  @spec usage() :: String.t()
  def usage, do: @usage

  @doc """
  Run the form `args` (the words after `/c quest`) for the player whose connection session is `session`.
  `opts` (tests): `:zone`, a module with `quest_command/3` (default the zone instance).
  """
  @spec run([String.t()], map(), keyword()) :: {:say, [String.t()], map()}
  def run(args, session, opts \\ [])
  def run(["list"], session, opts), do: ask(:list, session, opts)

  def run(["step" | words], session, opts) when words != [] do
    {query, last} = Enum.split(words, -1)

    case {Enum.join(query, " "), Integer.parse(hd(last))} do
      {query, {index, ""}} when query != "" and index >= 0 and index <= 31 ->
        case TeleportShortcuts.resolve_quest(
               query,
               session,
               Keyword.put(opts, :command, "/c quest step")
             ) do
          {:ok, id, session} ->
            ask({:step, id, index}, TeleportShortcuts.clear_offer(session), opts)

          {:say, _lines, _session} = said ->
            said
        end

      _ ->
        {:say, ["Usage: /c quest step <quest id or title words> <step number, 0 for the first>"],
         session}
    end
  end

  def run([verb | words], session, opts) when is_map_key(@verbs, verb) do
    command = "/c quest #{verb}"

    case Enum.join(words, " ") do
      "" ->
        {:say, ["Usage: #{command} <quest id or title words>"], session}

      query ->
        case TeleportShortcuts.resolve_quest(query, session, Keyword.put(opts, :command, command)) do
          {:ok, id, session} ->
            ask({Map.fetch!(@verbs, verb), id}, TeleportShortcuts.clear_offer(session), opts)

          {:say, _lines, _session} = said ->
            said
        end
    end
  end

  def run(["info" | words], session, opts) do
    case Enum.join(words, " ") do
      "" ->
        {:say, ["Usage: /c quest info <quest id or title words>"], session}

      query ->
        case TeleportShortcuts.resolve_quest(
               query,
               session,
               Keyword.put(opts, :command, "/c quest info")
             ) do
          {:ok, id, session} ->
            {:say, info_lines(info(id, session)), TeleportShortcuts.clear_offer(session)}

          {:say, _lines, _session} = said ->
            said
        end
    end
  end

  def run(_args, session, _opts), do: {:say, [@usage], session}

  # -- the zone ----------------------------------------------------------------------------

  defp ask(request, session, opts) do
    case perform(request, session, opts) do
      {:ok, reply} -> {:say, describe(reply), session}
      {:error, :not_in_world} -> {:say, ["You can only use /c quest in the world."], session}
    end
  end

  @doc """
  Make a quest change in the player's zone (`BezgelorWorld.Zone.QuestCommands`), shared by `/c quest`
  and the Field Kit: `request` is `:list` or `{verb, quest_id}` with verb `:add`, `:prep`, `:complete`,
  `:finish` or `:reset`. Returns the zone's answer (`describe/1` words it) or
  `{:error, :not_in_world}`. `opts[:zone]` replaces the zone instance (tests).
  """
  @spec perform(:list | {atom(), non_neg_integer()}, map(), keyword()) ::
          {:ok, term()} | {:error, :not_in_world}
  def perform(request, session, opts \\ []) do
    with world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid],
         {:ok, reply} <-
           Keyword.get(opts, :zone, Instance).quest_command(
             {world_id, session[:instance_id] || 1},
             guid,
             request
           ) do
      {:ok, reply}
    else
      _ -> {:error, :not_in_world}
    end
  end

  @doc "The verbs `perform/3` takes, by the word typed after `/c quest`."
  @spec verbs() :: %{String.t() => atom()}
  def verbs, do: @verbs

  @doc """
  What a tester sees about a quest before setting it up (`/c quest info`, the Field Kit): id, title,
  level, the level it needs, its zone and world, its givers, and where the player stands with it.
  """
  @spec info(non_neg_integer(), map()) :: map() | nil
  def info(quest_id, session) do
    case Info.get(quest_id) do
      {:ok, info} ->
        zone_id = Info.field(info, :worldZoneId)
        mine = Context.quest_info(session[:character_id], quest_id)

        # The world is where `/c tp quest` would go (its giver, else its first place).
        world_id =
          case TeleportShortcuts.to_quest(quest_id, session) do
            {:go, %{world_id: world_id}, _text, _session} -> world_id
            _ -> nil
          end

        %{
          id: quest_id,
          title: Context.quest_title(quest_id),
          level: Info.field(info, :conLevel),
          min_level: max(Info.field(info, :preq_level), 1),
          zone_id: if(zone_id > 0, do: zone_id),
          zone: zone_name(zone_id),
          world_id: world_id,
          world: world_id && Context.world_name(world_id, if(zone_id > 0, do: zone_id)),
          givers: giver_names(quest_id),
          state: (mine && mine[:state]) || "not in the quest log"
        }

      :error ->
        nil
    end
  end

  defp zone_name(zone_id) when zone_id > 0 do
    case BezgelorData.get_zone(zone_id) do
      {:ok, %{name_text_id: text_id}} when is_integer(text_id) ->
        BezgelorData.text_or_nil(text_id)

      _ ->
        nil
    end
  end

  defp zone_name(_), do: nil

  @doc "The lines `/c quest info` shows for `info/2`'s answer."
  @spec info_lines(map() | nil) :: [String.t()]
  def info_lines(nil), do: ["No such quest."]

  def info_lines(q) do
    where =
      [q.zone, q.world != q.zone && q.world, q.world_id && "world #{q.world_id}"]
      |> Enum.reject(&(&1 in [nil, false]))
      |> Enum.join(", ")

    givers =
      case q.givers do
        [] -> "no giver with a known place"
        names -> "given by " <> Enum.join(names, " or ")
      end

    [
      "#{quoted(q.title)} (quest #{q.id}): level #{q.level}, needs level #{q.min_level}" <>
        if(where == "", do: "", else: ", in #{where}") <> "; #{givers}.",
      "You: #{q.state}."
    ]
  end

  # -- the words ---------------------------------------------------------------------------

  @doc "The lines a chat command shows for a zone answer of `perform/3`."
  @spec describe(term()) :: [String.t()]
  def describe(reply), do: words(reply)

  defp words({:added, id, skipped}) do
    [
      "Gave you #{named(id)}." <>
        if(skipped == [], do: "", else: " Skipped: " <> Enum.join(skipped, "; ") <> ".")
    ]
  end

  defp words({:already_have, id}),
    do: [
      "You already have #{named(id)}. /c quest reset #{id} takes it away so you can take it again."
    ]

  defp words({:prepped, id, done, truncated?, remaining, standing, mentioned}) do
    completed =
      case done do
        [] -> "No earlier quest was left to complete."
        _ -> "Completed #{length(done)} earlier #{plural(done)}: #{list_quests(done)}."
      end

    cut =
      if truncated?,
        do: [" (The chain is long; I stopped early. Run it again to go further.)"],
        else: []

    heard =
      case mentioned do
        [] ->
          []

        _ ->
          [
            "Counted as heard the communicator calls the skipped steps would have rung, offering #{list_quests(mentioned)}."
          ]
      end

    [completed <> Enum.join(cut)] ++ heard ++ prep_outcome(id, remaining, standing)
  end

  defp words({:ready, id}),
    do: [
      "All objectives of #{named(id)} are done. It is ready to hand in (/c quest finish #{id})."
    ]

  defp words({:already_ready, id}),
    do: ["#{named(id)} is already ready to hand in (/c quest finish #{id})."]

  defp words({:stepped, id, index}),
    do: [
      "#{named(id)} is at step #{index}: the steps before it are done, the rest are yours to play."
    ]

  defp words({:no_step, id, index}),
    do: ["#{named(id)} has no step #{index} (the first is 0)."]

  defp words({:no_quest, id}),
    do: ["You do not have #{named(id)} in progress. /c quest add #{id} gives it to you."]

  defp words({:already_done, id}),
    do: ["You have already handed in #{named(id)}. /c quest reset #{id} lets you take it again."]

  defp words({:finished, id, choice?}) do
    [
      "Handed in #{named(id)} with its rewards." <>
        if(choice?, do: " It offers a choice of reward; none was picked.", else: "")
    ]
  end

  defp words({:reset, id, was}) do
    [
      "Took #{named(id)} out of your quest log and history. /c quest add #{id} (or its giver) gives it again." <>
        if(was == @completed,
          do: " If your quest log still shows it as done, log out and in once.",
          else: ""
        )
    ]
  end

  defp words({:no_trace, id}), do: ["You have no trace of #{named(id)} to reset."]

  defp words({:list, []}), do: ["You have no active quests."]

  defp words({:list, quests}) do
    ["Your active quests:" | Enum.map(quests, &list_line/1)]
  end

  defp words({:error, :not_finished}),
    do: ["Could not hand it in; nothing was granted. Look at the server log."]

  defp words({:error, reason}), do: ["That did not work (#{inspect(reason)})."]

  defp prep_outcome(id, _remaining, @completed),
    do: ["You have already finished #{named(id)}. /c quest reset #{id} lets you take it again."]

  defp prep_outcome(id, _remaining, standing) when standing in [@accepted, @achieved],
    do: ["You already have #{named(id)}."]

  defp prep_outcome(id, [], nil) do
    case giver_names(id) do
      [] ->
        ["#{named(id)} has no giver; /c quest add #{id} gives it to you."]

      names ->
        [
          "#{named(id)} is now offered by #{Enum.join(names, " or ")}. /c tp quest #{id} takes you there."
        ]
    end
  end

  defp prep_outcome(id, remaining, nil),
    do: [
      "#{named(id)} is still not offered: " <>
        Enum.join(remaining, "; ") <> ". /c quest add #{id} gives it anyway."
    ]

  defp list_line(%{id: id, state: state, progress: progress}) do
    status =
      cond do
        state == @achieved ->
          "ready to hand in"

        progress == [] ->
          "in progress"

        true ->
          Enum.map_join(progress, ", ", fn {have, need} ->
            "#{shown(have, need)}/#{shown(need, need)}"
          end)
      end

    "#{id} #{quoted(Context.quest_title(id))} - #{status}"
  end

  # Dynamic objectives count per mille; the player sees a percentage.
  defp shown(value, 1000), do: "#{div(value, 10)}%"
  defp shown(value, _need), do: Integer.to_string(value)

  defp list_quests(ids) do
    shown = Enum.take(ids, 12)
    rest = length(ids) - length(shown)

    Enum.map_join(shown, ", ", &"#{&1} #{quoted(Context.quest_title(&1))}") <>
      if(rest > 0, do: " and #{rest} more", else: "")
  end

  defp plural([_]), do: "quest"
  defp plural(_), do: "quests"

  defp giver_names(id) do
    id
    |> Relations.givers()
    |> Enum.map(fn creature_id ->
      case BezgelorData.get_creature_with_name(creature_id) do
        {:ok, %{name: name}} when is_binary(name) and name != "" -> name
        _ -> "creature #{creature_id}"
      end
    end)
    |> Enum.uniq()
    |> Enum.take(3)
  end

  defp named(id) do
    case Info.get(id) do
      {:ok, _} -> "#{quoted(Context.quest_title(id))} (quest #{id})"
      :error -> "quest #{id}"
    end
  end

  defp quoted(nil), do: "(untitled)"
  defp quoted(title), do: "'#{String.trim(title)}'"
end
