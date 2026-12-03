defmodule BezgelorProtocol.Notices do
  @moduledoc """
  Login notices as client packets (pure; docs/design/login-notices.md).

  The client's Welcome window cannot show server text: its Live Events box lists LiveEvent
  table rows with their own localised text (docs/research/2026-10-13-welcome-window.md). The
  notices go where the client does show server text:

  * **Character select:** ServerRealmMessages (0x0763), sent by the realm server after
    authentication. The client keeps them (`PreGameLib.GetLastRealmMessages`) and the character
    select screen lists them in its realm message box at the top left (Character.lua
    `HelperServerMessages`: one line per message, BurntYellow, the box at most 75 pixels high).
    One message per notice, the title only, once per client language: the client picks the
    string by its own language, with no bounds check.
  * **In game:** ServerRealmBroadcast (0x03E1). Tier Low is a chat line; tier High opens the
    client's realm broadcast window (FloatTextPanel.lua `OnRealmBroadcastTierHigh`: a window with
    a close button, one per message) and adds the chat line.
  """

  alias BezgelorDb.Schema.Notice
  alias BezgelorProtocol.Packets.Realm.ServerRealmMessages
  alias BezgelorProtocol.Packets.World.ServerRealmBroadcast

  # The character select box shows about five lines before it cuts off (75 pixels of
  # CRB_Interface10_B); three titles leave room for a title that wraps.
  @character_select_limit 3
  # At most this many notices in game per login, so a long list never floods the chat.
  @in_world_limit 5

  # The strings of a realm message are indexed by the client's language: its Language table ID
  # minus one (DB/Language.tbl: en-US 0, de-DE 1, fr-FR 2, zh-CN 4; ID 4 is unused). The client
  # reads that index with no bounds check, so every row up to the highest ID needs a string.
  # Notices are not translated, so every language gets the title (an empty string would also
  # fall back to the first, but a copy does not depend on that).
  @client_languages 5

  def character_select_limit, do: @character_select_limit
  def in_world_limit, do: @in_world_limit

  @doc "ServerRealmMessages for the character select box: the titles of the first notices that ask for it."
  @spec realm_messages([Notice.t()]) :: ServerRealmMessages.t()
  def realm_messages(notices) do
    messages =
      notices
      |> Enum.filter(& &1.show_at_character_select)
      |> Enum.take(@character_select_limit)
      |> Enum.with_index()
      |> Enum.map(fn {n, i} ->
        %ServerRealmMessages.Message{
          index: i,
          message: n.title,
          messages: List.duplicate(n.title, @client_languages)
        }
      end)

    %ServerRealmMessages{messages: messages}
  end

  @doc """
  What to send in game at login, in order: `{notice, tier}` with tier `:high` (the window) for a
  window notice, at every login, else `:low` (a chat line).
  `seen` maps notice ids to the version the account saw (`BezgelorDb.Notices.seen_versions/2`).
  """
  @spec in_world([Notice.t()], %{integer() => integer()}) :: [{Notice.t(), :high | :low}]
  def in_world(notices, seen) do
    notices
    |> Enum.take(@in_world_limit)
    |> Enum.map(fn n -> {n, tier(n, Map.get(seen, n.id))} end)
  end

  # A window notice opens the window at every login while it is published (owner decision,
  # 2026-10-14: staff unpublish or demote old notices). `seen` is still recorded, unused here.
  defp tier(%Notice{delivery: "window"}, _seen), do: :high
  defp tier(%Notice{}, _seen), do: :low

  @doc "The notice as one ServerRealmBroadcast at `tier`."
  @spec broadcast(Notice.t(), :high | :low) :: struct()
  def broadcast(%Notice{} = n, :high), do: ServerRealmBroadcast.new(:high, window_text(n))
  def broadcast(%Notice{} = n, tier), do: ServerRealmBroadcast.new(tier, text(n))

  @doc "The notice's chat text, on one line: `Title: body link` (line breaks in the body become spaces)."
  @spec text(Notice.t()) :: String.t()
  def text(%Notice{title: title, body: body, link: link}) do
    body = if blank?(body), do: body, else: body |> String.split(~r/\r?\n/, trim: true) |> Enum.map_join(" ", &String.trim/1)

    [title <> if(blank?(body), do: "", else: ": " <> body), link]
    |> Enum.reject(&blank?/1)
    |> Enum.join(" ")
  end

  # The client's broadcast window is an MLWindow whose text is AML inside a <T> tag
  # (FloatTextPanel.lua `OnRealmBroadcastTierHigh`, FloatTextPanel.xml `RealmBroadcastText`).
  # A newline inside the <T> breaks the line: the client's own character select box
  # joins its realm messages with "\n" inside one <T> (Character.lua
  # `HelperServerMessages`, MLWindow `RealmMessage`). There is no BR element: the
  # string "BR" is nowhere in WildStar64.exe, so `<BR />` was dropped and the
  # lines ran together (docs/research/2026-10-14-teleport-arrival-and-welcome.md).
  # So the window gets the title, a blank line, the body with each of its lines
  # kept, and the link.
  @br "\n"

  @doc "The notice's window text: title, blank line, body lines, blank line, link (newlines, which AML keeps)."
  @spec window_text(Notice.t()) :: String.t()
  def window_text(%Notice{title: title, body: body, link: link}) do
    body_lines =
      if blank?(body), do: [], else: body |> String.split(~r/\r?\n/) |> Enum.map(&String.trim_trailing/1)

    [[title], body_lines, if(blank?(link), do: [], else: [link])]
    |> Enum.reject(&(&1 == []))
    |> Enum.map(&Enum.join(&1, @br))
    |> Enum.join(@br <> @br)
  end

  defp blank?(s), do: s in [nil, ""]
end
