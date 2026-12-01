defmodule BezgelorWorld.QuestShortcutsTest do
  @moduledoc """
  `/c quest ...` parsing, the title search with its numbered list and pick, and the words of each reply,
  over the real quest titles and a stand-in for the zone (the zone's own work is in
  `BezgelorWorld.Quest.QuestCommandTest`).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.QuestShortcuts, as: Shortcuts

  # Answers each request with the reply the test put in the process dictionary, and tells the test what it was asked.
  defmodule Zone do
    def quest_command(zone, guid, request) do
      send(Process.get(:test), {:asked, zone, guid, request})
      {:ok, Process.get(:reply, {:list, []})}
    end
  end

  defp session(extra \\ %{}),
    do: Map.merge(%{world_id: 51, instance_id: 1, entity_guid: 77}, extra)

  defp run(args, session, reply \\ nil) do
    Process.put(:test, self())
    if reply, do: Process.put(:reply, reply)
    Shortcuts.run(args, session, zone: Zone)
  end

  test "a quest id goes to the zone as typed, and the reply is worded" do
    assert {:say, [text], _} =
             run(
               ["add", "5960"],
               session(),
               {:added, 5960, ["finish 'Reporting' first", "Dominion only"]}
             )

    assert_received {:asked, {51, 1}, 77, {:add, 5960}}

    assert text ==
             "Gave you 'Skeech Incursion' (quest 5960). Skipped: finish 'Reporting' first; Dominion only."

    assert {:say, [text], _} = run(["add", "5960"], session(), {:added, 5960, []})
    assert text == "Gave you 'Skeech Incursion' (quest 5960)."
  end

  test "each verb asks for its own change" do
    for {verb, request} <- [prep: :prep, complete: :complete, finish: :finish, reset: :reset] do
      run([Atom.to_string(verb), "5960"], session(), {:list, []})
      assert_received {:asked, _, _, {^request, 5960}}
    end

    run(["list"], session(), {:list, []})
    assert_received {:asked, _, _, :list}
  end

  test "step takes the quest and a step number, and words the reply" do
    assert {:say, [text], _} = run(["step", "5960", "1"], session(), {:stepped, 5960, 1})
    assert_received {:asked, {51, 1}, 77, {:step, 5960, 1}}
    assert text =~ "'Skeech Incursion' (quest 5960) is at step 1"

    assert {:say, [text], _} = run(["step", "5960", "9"], session(), {:no_step, 5960, 9})
    assert_received {:asked, _, _, {:step, 5960, 9}}
    assert text =~ "has no step 9"

    # No step number, or a bad one: the usage, and nothing asked.
    for args <- [["step", "5960"], ["step", "5960", "x"], ["step", "5960", "40"]] do
      assert {:say, [usage], _} = run(args, session())
      assert usage =~ "Usage: /c quest step"
    end

    refute_received {:asked, _, _, _}
  end

  test "title words find the quest; several matches give a numbered list that a number picks from" do
    assert {:say, [header | lines], listed} = run(["add", "skeech"], session(), {:ready, 1})
    refute_received {:asked, _, _, _}
    assert header == "Several quests match. Type /c quest add <number>:"
    assert Enum.any?(lines, &(&1 =~ ~r/^\d\. Skeech Incursion \(quest 5960\)$/))

    [n] =
      for line <- lines, line =~ "(quest 5960)", [_, n] <- [Regex.run(~r/^(\d)\./, line)], do: n

    # The number picks from the list of the same command...
    assert {:say, _, picked} = run(["add", n], listed, {:added, 5960, []})
    assert_received {:asked, _, _, {:add, 5960}}
    refute Map.has_key?(picked, :tp_offered)

    # ... and a unique title needs no list.
    assert {:say, _, _} = run(["prep", "skeech", "incursion"], session(), {:ready, 5960})
    assert_received {:asked, _, _, {:prep, 5960}}
  end

  test "a number from another command's list is not a pick" do
    {:say, [_ | _], listed} = run(["add", "skeech"], session(), {:ready, 1})

    # `/c quest reset 1` is quest 1 (or no quest), not entry 1 of the add list.
    case run(["reset", "1"], listed, {:no_trace, 1}) do
      {:say, ["No quest has the id 1."], _} -> refute_received {:asked, _, _, _}
      {:say, _, _} -> assert_received {:asked, _, _, {:reset, 1}}
    end
  end

  test "an unknown id or title, a missing argument and an unknown form say what to type" do
    assert {:say, ["No quest has the id 999999."], _} = run(["add", "999999"], session())

    assert {:say, ["No quest title has those words in it."], _} =
             run(["add", "zzzqq", "nobodyx"], session())

    assert {:say, ["Usage: /c quest add <quest id or title words>"], _} = run(["add"], session())
    assert {:say, [usage], _} = run(["frobnicate"], session())
    assert usage =~ "/c quest add" and usage =~ "/c quest prep" and usage =~ "/c quest list"
    refute_received {:asked, _, _, _}
  end

  test "outside the world it says so" do
    assert {:say, ["You can only use /c quest in the world."], _} = run(["list"], %{})
  end

  test "the replies" do
    ready =
      "All objectives of 'Skeech Incursion' (quest 5960) are done. It is ready to hand in (/c quest finish 5960)."

    assert {:say, [^ready], _} = run(["complete", "5960"], session(), {:ready, 5960})

    assert {:say, [text], _} = run(["finish", "5960"], session(), {:finished, 5960, true})

    assert text ==
             "Handed in 'Skeech Incursion' (quest 5960) with its rewards. It offers a choice of reward; none was picked."

    assert {:say, [text], _} = run(["reset", "5960"], session(), {:reset, 5960, 3})
    assert text =~ "Took 'Skeech Incursion' (quest 5960) out of your quest log and history."
    assert text =~ "log out and in once"

    assert {:say, [text], _} = run(["complete", "5960"], session(), {:no_quest, 5960})
    assert text =~ "You do not have 'Skeech Incursion'" and text =~ "/c quest add 5960"

    assert {:say, ["You have no active quests."], _} = run(["list"], session(), {:list, []})

    assert {:say, [header, line1, line2], _} =
             run(
               ["list"],
               session(),
               {:list,
                [
                  %{id: 5960, state: 1, progress: [{250, 1000}, {2, 5}]},
                  %{id: 3480, state: 2, progress: [{8, 8}]}
                ]}
             )

    assert header == "Your active quests:"
    assert line1 == "5960 'Skeech Incursion' - 25%/100%, 2/5"
    assert line2 =~ ~r/^3480 '.+' - ready to hand in$/
  end

  test "prep says what it completed and where the giver is" do
    done = [5857, 5859, 5860, 5959]

    assert {:say, [completed, offered], _} =
             run(["prep", "5960"], session(), {:prepped, 5960, done, false, [], nil, []})

    assert completed =~
             ~r/^Completed 4 earlier quests: 5857 '.+', 5859 '.+', 5860 '.+', 5959 '.+'\.$/

    assert offered ==
             "'Skeech Incursion' (quest 5960) is now offered by The Caretaker. /c tp quest 5960 takes you there."

    assert {:say, [none, _], _} =
             run(["prep", "5960"], session(), {:prepped, 5960, [], false, [], nil, []})

    assert none == "No earlier quest was left to complete."

    assert {:say, [_, still], _} =
             run(
               ["prep", "5960"],
               session(),
               {:prepped, 5960, [], false, ["needs level 40"], nil, []}
             )

    assert still =~ "is still not offered: needs level 40. /c quest add 5960 gives it anyway."

    assert {:say, [_, had], _} =
             run(["prep", "5960"], session(), {:prepped, 5960, [], false, [], 1, []})

    assert had =~ "You already have"

    assert {:say, [_, heard, _], _} =
             run(["prep", "5960"], session(), {:prepped, 5960, done, false, [], nil, [5960]})

    assert heard ==
             "Counted as heard the communicator calls the skipped steps would have rung, offering 5960 'Skeech Incursion'."
  end
end
