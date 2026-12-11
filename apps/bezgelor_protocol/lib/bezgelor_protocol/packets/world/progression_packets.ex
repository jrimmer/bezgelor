# Titles, reputation and realm-first announcements (NexusForever layouts,
# bit-packed with no alignment; widths confirmed by the client's parser, see
# test/client_oracle/progression_packets_test.exs). The Lua side of each is in
# docs/community/lua-api (PlayerTitleChange, UnitTitleChanged, PlayerTitleUpdate,
# AlertTitle, ReputationChanged, ReputationLevel, RealmFirstAchievementAnnounce).

defmodule BezgelorProtocol.Packets.World.ServerTitleSet do
  @moduledoc """
  ServerTitleSet (0x0189), to everyone who sees the unit: `guid`'s active title
  is now `title` (CharacterTitle id; 0 for none). Fires PlayerTitleChange for the
  player's own unit, UnitTitleChanged for others.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct guid: 0, title: 0

  @impl true
  def opcode, do: :server_title_set

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok, writer |> PacketWriter.write_bits(p.guid, 32) |> PacketWriter.write_bits(p.title, 14)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerTitleUpdate do
  @moduledoc """
  ServerTitleUpdate (0x018A), to the player: a title was gained
  (`already_owned: false`), granted again (`already_owned: true`: "You have
  already earned the title") or lost (`revoked: true`). The client adds or
  marks the title itself - with its CharacterTitle lifetime - and raises
  PlayerTitleUpdate and AlertTitle ("You have earned the title %s").
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct title_id: 0, already_owned: false, revoked: false

  @impl true
  def opcode, do: :server_title_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.title_id, 14)
     |> PacketWriter.write_bits(if(p.already_owned, do: 1, else: 0), 1)
     |> PacketWriter.write_bits(if(p.revoked, do: 1, else: 0), 1)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerTitles do
  @moduledoc """
  ServerTitles (0x018B), to the player at world entry: every title it owns.
  Each entry is `%{title_id, revoked, time_remaining}` (seconds; `in_schedule`
  is always false: schedules aren't ported).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct titles: []

  @impl true
  def opcode, do: :server_titles

  @impl true
  def write(%__MODULE__{titles: titles}, writer) do
    writer = PacketWriter.write_bits(writer, length(titles), 32)

    {:ok,
     Enum.reduce(titles, writer, fn title, w ->
       w
       |> PacketWriter.write_bits(title.title_id, 14)
       |> PacketWriter.write_bits(if(Map.get(title, :revoked, false), do: 1, else: 0), 1)
       |> PacketWriter.write_bits(if(Map.get(title, :in_schedule, false), do: 1, else: 0), 1)
       |> PacketWriter.write_bits(Map.get(title, :time_remaining, 0), 32)
     end)}
  end
end

defmodule BezgelorProtocol.Packets.World.ClientTitleSet do
  @moduledoc """
  ClientTitleSet (0x078E): the player picks its active title (`CharacterTitle.SetTitle`;
  0 clears it). Client pack layout: `title_id` 14 bits.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct title_id: 0

  @impl true
  def opcode, do: :client_title_set

  @impl true
  def read(reader) do
    with {:ok, title_id, reader} <- PacketReader.read_bits(reader, 14) do
      {:ok, %__MODULE__{title_id: title_id}, reader}
    end
  end
end

defmodule BezgelorProtocol.Packets.World.ServerReputationUpdate do
  @moduledoc """
  ServerReputationUpdate (0x01A5), to the player: its reputation with
  `faction_id` (Faction2 id) changed by `value`.

  `value` is a **delta** (the client adds it to what it holds, from the
  ServerPlayerCreate reputation list; decompiled handler 0x1403cae70), not the
  new total. The client ignores the update when the faction is the player's own
  base faction, when `value` is 0, and for a Faction2 with flag bit 0 set or no
  name. It then shows the chat line and floater, raises ReputationLevel when a
  level boundary is crossed and ReputationChanged for the window.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct faction_id: 0, value: 0.0

  @impl true
  def opcode, do: :server_reputation_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.faction_id, 14)
     |> PacketWriter.write_float32_bits(p.value * 1.0)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRealmFirstAchievement do
  @moduledoc """
  ServerRealmFirstAchievement (0x075F), to everyone: `name` (a player or guild)
  was the first on the realm to earn an achievement (RealmFirstAchievementAnnounce).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct achievement_id: 0, guild?: false, name: ""

  @impl true
  def opcode, do: :server_realm_first_achievement

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.achievement_id, 15)
     |> PacketWriter.write_bits(if(p.guild?, do: 1, else: 0), 1)
     |> PacketWriter.write_wide_string(p.name)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerReputationOverrideAdd do
  @moduledoc """
  ServerReputationOverrideAdd (0x08D7), to the player: unit `unit_id` (the player's own unit) holds
  `value` (a reputation amount, as ServerReputationUpdate's list has it) with `faction_id`, ahead of
  its reputation list. The client keeps the overrides in a map of its own beside the reputation
  list (+0x1bb8 and +0x1b98 of the player object): 0x1403cb6e0 finds or inserts the faction's entry
  and stores the float at +0x24, with no check of the faction (so it also takes a Faction2 the
  reputation window does not track, flag bit 0, which ServerReputationUpdate drops: the Coldburrow
  Skeech 463); 0x1403cb770 (ServerReputationOverrideRemove) erases it. The faction table's callback
  (0x1403cac00) looks a faction up in the overrides first, then in the list, and reads +0x24 of
  either the same way, so the amount goes through the same reputation ladder. Layout from the
  client's parser (docs/community/protocol/families/reputation.md):
  unit id 32 bits, faction 14 bits, value float32.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, faction_id: 0, value: 0.0

  @impl true
  def opcode, do: :server_reputation_override_add

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.unit_id, 32)
     |> PacketWriter.write_bits(p.faction_id, 14)
     |> PacketWriter.write_float32_bits(p.value * 1.0)}
  end
end
