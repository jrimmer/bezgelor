defmodule BezgelorWorld.Scripts.ColdburrowEggFieldTest do
  @moduledoc "The egg field of Coldburrow Cavern: twelve Xenobite Eggs round the moss's middle, each back 300 s after it is smashed."
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorWorld.Scripts.ColdburrowEggField, as: Field

  @middle {5038.5, -715.15, -5756.88}

  test "twelve eggs within 5 m of the middle, at its height" do
    spots = Field.spots()
    assert length(spots) == 12
    assert length(Enum.uniq(spots)) == 12

    for {x, y, z} = s <- spots do
      {mx, my, mz} = @middle
      assert y == my, inspect(s)
      assert :math.sqrt((x - mx) * (x - mx) + (z - mz) * (z - mz)) <= 5.01
    end

    {actions, _} = Field.on_load(nil)
    assert Enum.count(actions, &match?({:spawn, 12_836, _, _}, &1)) == 12
  end

  test "a smashed egg of the field comes back at its spot; other eggs are left alone" do
    [_, spot | _] = Field.spots()
    egg = %{type: :creature, creature_id: 12_836, position: spot}

    assert [{:despawn, {:spawned, {:egg, 1}}}, {:timer, {:back, 1}, 300_000}] =
             Field.on_unit_death(egg, 42, nil)

    assert [{:spawn, 12_836, ^spot, %{tag: {:egg, 1}}}] = Field.on_timer({:back, 1}, nil, nil)

    captured = %{egg | position: {4915.955, -709.4783, -5666.084}}
    assert :ok = Field.on_unit_death(captured, 42, nil)
  end
end
