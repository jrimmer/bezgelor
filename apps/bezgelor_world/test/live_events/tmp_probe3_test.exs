defmodule BezgelorWorld.LiveEvents.TmpProbe3Test do
  use BezgelorWorld.ScriptCase, async: false
  @moduletag timeout: 300_000
  alias BezgelorWorld.Zone.Instance
  alias BezgelorWorld.Scripts.Winterfest.Deals
  @event 679
  @deal_objective 4476
  @price_bar 80_254
  @shopper_place {470.0, -908.1, 280.0}

  defp zone do
    start_zone(world_id: 3094, instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
猛地 = nil)
  end
end
