defmodule BezgelorProtocol.ClientOracle.CombatOptionsPacketsTest do
  @moduledoc """
  The combat option messages against the client's own packers. ClientCombatOptions (0x00D5): its
  12-byte struct (casting options, hide others, hidden categories; a uint32 each) becomes 19 bits,
  which our handler reads back. ClientCombatLogDisableOthers (0x0248) and
  ClientCombatLogDisables (0x0249): a uint32 each.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle

  alias BezgelorProtocol.Handler.OptionsHandler.{
    CombatLogDisableOthers,
    CombatLogDisables,
    CombatOptions
  }

  @state %{session_data: %{}}

  test "ClientCombatOptions is 19 bits, read back by the handler" do
    for {casting, others, disables, bytes} <- [
          {15, 1, 0x3FFF, <<0xFF, 0xFF, 0x07>>},
          {2, 0, 5, <<0xA2, 0x00, 0x00>>},
          {0, 1, 0x2000, <<0x10, 0x00, 0x04>>}
        ] do
      struct = <<casting::little-32, others::little-32, disables::little-32>>
      assert {:ok, ^bytes, 19} = ClientOracle.pack(:client_combat_options, struct)

      assert {:ok, state} = CombatOptions.handle(bytes, @state)

      assert state.session_data.options ==
               %{
                 0 => casting,
                 :combat_log_disable_others => others,
                 :combat_log_disables => disables
               }
    end
  end

  test "ClientCombatLogDisableOthers and ClientCombatLogDisables are a uint32, read back" do
    for {opcode, handler, key, value} <- [
          {:client_combat_log_disable_others, CombatLogDisableOthers, :combat_log_disable_others,
           1},
          {:client_combat_log_disables, CombatLogDisables, :combat_log_disables, 0x2005}
        ] do
      assert {:ok, payload, 32} = ClientOracle.pack(opcode, <<value::little-32>>)
      assert {:ok, state} = handler.handle(payload, @state)
      assert state.session_data.options == %{key => value}
    end
  end
end
