defmodule BezgelorWorld.Matching.HooksTest do
  @moduledoc "What the group finder runs in a player's connection. The test process is the connection."
  use ExUnit.Case, async: false

  alias BezgelorWorld.{Instances, WorldManager}
  alias BezgelorWorld.Matching.{Core, Manager}

  setup do
    on_exit(fn ->
      :sys.replace_state(Manager, fn s -> %{s | core: Core.new()} end)
      for i <- Instances.list(), do: Instances.force_reset(i.key)
    end)
  end

  test "the teleport into a match moves only the character that is in it" do
    id = System.unique_integer([:positive]) + 900_000_000
    :ok = WorldManager.register_session(id, id, "Matched", self())
    on_exit(fn -> WorldManager.unregister_session(id) end)

    # Evil from the Ether, one player.
    assert :ok = Manager.force_match([id], 107)
    assert_receive {:run, _from, _ref, teleport}, 30_000
    %{instance: key} = Core.match_of(Manager.state(), id)

    # In the instance already, so the character of the match gets `:ok` and stays.
    state = fn cid -> %{session_data: %{character_id: cid, character_name: "Matched", zone_key: key}} end
    assert {:ok, [], _} = teleport.(state.(id))

    # The player logged out and plays another character on the same connection.
    other = state.(id + 1)
    assert {{:error, :not_in_world}, [], ^other} = teleport.(other)
  end
end
