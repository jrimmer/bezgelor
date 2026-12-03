defmodule BezgelorProtocol.NoticesTest do
  @moduledoc "Login notices as packets: the character select titles, the in-game tiers and text, the bytes."
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorDb.Schema.Notice
  alias BezgelorProtocol.{Notices, PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.Realm.ServerRealmMessages
  alias BezgelorProtocol.Packets.World.ServerRealmBroadcast

  defp n(id, attrs \\ %{}),
    do: struct!(Notice, Map.merge(%{id: id, title: "T#{id}", body: "", status: "published", version: 1}, attrs))

  test "character select: the titles of the first three notices that ask for it, indexed from 0" do
    notices = [n(1), n(2, %{show_at_character_select: false}), n(3), n(4), n(5)]

    assert %ServerRealmMessages{messages: messages} = Notices.realm_messages(notices)
    assert Enum.map(messages, &{&1.index, &1.message}) == [{0, "T1"}, {1, "T3"}, {2, "T4"}]
    assert Notices.realm_messages([]) == %ServerRealmMessages{messages: []}
  end

  test "character select: each title is sent once per client language (the client indexes by language)" do
    packet = Notices.realm_messages([n(1), n(2)])
    # One string for every Language.tbl row up to zh-CN (index 4).
    assert Enum.map(packet.messages, & &1.messages) == [List.duplicate("T1", 5), List.duplicate("T2", 5)]

    assert {:ok, writer} = ServerRealmMessages.write(packet, PacketWriter.new())
    reader = PacketReader.new(PacketWriter.to_binary(writer))
    assert {:ok, 2, reader} = PacketReader.read_uint32(reader)

    Enum.reduce([{0, "T1"}, {1, "T2"}], reader, fn {index, title}, reader ->
      assert {:ok, ^index, reader} = PacketReader.read_bits(reader, 32)
      assert {:ok, 5, reader} = PacketReader.read_bits(reader, 8)

      Enum.reduce(1..5, reader, fn _, reader ->
        assert {:ok, ^title, reader} = PacketReader.read_wide_string(reader)
        reader
      end)
    end)
  end

  test "in game: a window notice is the window at every login, seen or not; everything else a chat line" do
    notices = [n(1, %{delivery: "window", version: 2}), n(2, %{delivery: "window"}), n(3, %{delivery: "chat"})]
    seen = %{1 => 1, 2 => 1}

    assert Enum.map(Notices.in_world(notices, seen), fn {x, t} -> {x.id, t} end) == [{1, :high}, {2, :high}, {3, :low}]
    assert Enum.map(Notices.in_world(notices, %{}), &elem(&1, 1)) == [:high, :high, :low]
  end

  test "in game: at most five per login" do
    assert length(Notices.in_world(Enum.map(1..8, &n/1), %{})) == Notices.in_world_limit()
  end

  test "text: title, body and link" do
    assert Notices.text(n(1, %{title: "Patch 0.2", body: "New quests.", link: "https://x.example/n"})) ==
             "Patch 0.2: New quests. https://x.example/n"

    assert Notices.text(n(1, %{title: "Only a title", body: ""})) == "Only a title"
  end

  test "text keeps a chat line on one line; the window text breaks lines with newlines" do
    notice = n(1, %{title: "Release notes", body: "New: five adventures.\nFixed: houses.", link: "https://x.example/n"})
    assert Notices.text(notice) == "Release notes: New: five adventures. Fixed: houses. https://x.example/n"

    assert Notices.window_text(notice) ==
             "Release notes\n\nNew: five adventures.\nFixed: houses.\n\nhttps://x.example/n"

    assert Notices.window_text(n(1, %{title: "Only a title", body: ""})) == "Only a title"
  end

  test "broadcast bytes: tier 0 for the window, 2 for a chat line, then the text" do
    for {tier, code} <- [high: 0, low: 2] do
      packet = Notices.broadcast(n(1, %{title: "Hi", body: "there"}), tier)
      assert %ServerRealmBroadcast{tier: ^code} = packet
      {:ok, w} = ServerRealmBroadcast.write(packet, PacketWriter.new())
      r = PacketReader.new(PacketWriter.to_binary(w))
      assert {:ok, ^code, r} = PacketReader.read_bits(r, 2)
      expected = if tier == :high, do: "Hi\n\nthere", else: "Hi: there"
      assert {:ok, ^expected, _} = PacketReader.read_wide_string(r)
    end
  end
end
