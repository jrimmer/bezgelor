defmodule BezgelorWorld.LiveEvents.TmpProbe7Test do
  use ExUnit.Case, async: false
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  test "once per press" do
    d = Definitions.get(679) |> Map.put(:sequence, [[4574], [4476]]) |> Map.put(:start, %{kind: :script})
    {e, _} = PublicEvent.new(BezgelorData.PublicEvents.template(679), d, 0)
    {e, _} = PublicEvent.join(e, @player, 0)
    {e, _} = PublicEvent.tick(e, 1000, %{4574 => 1})
    t0 = System.monotonic_time(:millisecond)
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_238], t0)
    IO.inspect(e.objectives[4476].count, label: "c1")
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_238], t0 + 500)
    IO.inspect(e.objectives[4476].count, label: "c2 (+500ms)")
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_238], t0 + 3000)
    IO.inspect(e.objectives[4476].count, label: "c3 (+3000ms)")
  end
end
