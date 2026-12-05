defmodule BezgelorWorld.Combat.InterruptEndsTelegraphTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Zone.CombatHooks

  defp stopped(pending) do
    me = self()
    CombatHooks.casts_stopped(pending, fn op, data -> send(me, {op, data}) end)
    {:messages, messages} = Process.info(self(), :messages)
    for {op, <<id::little-32, _::binary>>} <- messages, do: {op, id}
  end

  test "an interrupted cast with a warning area is ended, not only finished" do
    pending = %{7 => %{spell4: %{id: 1, cast_time: 2000}, telegraphs: [:area]}}

    assert stopped(pending) == [server_spell_interrupted1: 7, server_spell_finish: 7]
  end

  test "an interrupted cast with no area only finishes" do
    assert stopped(%{8 => %{spell4: %{id: 1, cast_time: 2000}, telegraphs: nil}}) == [server_spell_finish: 8]
  end
end
