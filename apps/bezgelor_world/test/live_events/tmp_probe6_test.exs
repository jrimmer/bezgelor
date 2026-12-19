defmodule BezgelorWorld.LiveEvents.TmpProbe6Test do
  use ExUnit.Case, async: false
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  test "once" do
    d = Definitions.get(679) |> Map.put(:sequence, [[4574], [4476]]) |> Map.put(:start, %{kind: :script})
    IO.inspect(d.abilities[4476], label: "def")
    {e, _} = PublicEvent.new(BezgelorData.PublicEvents.template(679), d, 0)
    {e, _} = PublicEvent.join(e, @player, 0)
    {e, _} = PublicEvent.tick(e, 1000, %{4574 => 1})
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_238], 2000)
    IO.inspect(e.objectives[4476].count, label: "count after 1")
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_238, 68_238], 2100)
    IO.inspect(e.objectives[4476].count, label: "count after 2")
  end
end
