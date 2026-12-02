defmodule BezgelorProtocol.Handler.CombatOptionsHandlerTest do
  @moduledoc """
  The client's combat options, from literal bytes: ClientCombatOptions (0x00D5, 4 + 1 + 14 bits),
  ClientCombatLogDisableOthers (0x0248) and ClientCombatLogDisables (0x0249), a uint32 each. The
  values are kept in the session. The client's own packer checks the bytes in
  `client_oracle/combat_options_packets_test.exs`.
  """
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  import ExUnit.CaptureLog

  alias BezgelorProtocol.Handler.OptionsHandler

  alias BezgelorProtocol.Handler.OptionsHandler.{
    CombatLogDisableOthers,
    CombatLogDisables,
    CombatOptions
  }

  alias BezgelorProtocol.PacketRegistry

  @state %{session_data: %{}}

  defp options(handler, payload, state \\ @state) do
    assert {:ok, state} = handler.handle(payload, state)
    state.session_data[:options]
  end

  test "the three messages are handled" do
    assert PacketRegistry.lookup(:client_combat_options) == CombatOptions
    assert PacketRegistry.lookup(:client_combat_log_disable_others) == CombatLogDisableOthers
    assert PacketRegistry.lookup(:client_combat_log_disables) == CombatLogDisables
  end

  test "ClientCombatOptions: casting options 4 bits, hide others 1 bit, hidden categories 14 bits" do
    assert options(CombatOptions, <<0xFF, 0xFF, 0x07>>) ==
             %{0 => 15, :combat_log_disable_others => 1, :combat_log_disables => 0x3FFF}

    assert options(CombatOptions, <<0xA2, 0x00, 0x00>>) ==
             %{0 => 2, :combat_log_disable_others => 0, :combat_log_disables => 5}
  end

  test "ClientCombatLogDisableOthers and ClientCombatLogDisables: a uint32 each, kept with the others" do
    state = %{session_data: %{options: %{0 => 3, 1 => 1}}}
    {:ok, state} = CombatLogDisableOthers.handle(<<1, 0, 0, 0>>, state)
    {:ok, state} = CombatLogDisables.handle(<<0x05, 0x20, 0, 0>>, state)

    assert state.session_data.options ==
             %{0 => 3, 1 => 1, :combat_log_disable_others => 1, :combat_log_disables => 0x2005}
  end

  test "a message too short to read is logged and changes nothing" do
    for {handler, name, payload} <- [
          {CombatOptions, "ClientCombatOptions", <<0xFF, 0xFF>>},
          {CombatLogDisableOthers, "ClientCombatLogDisableOthers", <<1, 0, 0>>},
          {CombatLogDisables, "ClientCombatLogDisables", <<>>}
        ] do
      log = capture_log(fn -> assert handler.handle(payload, @state) == {:ok, @state} end)
      assert log =~ "[Options]"
      assert log =~ name
    end
  end

  test "ClientOptions still stores by option type beside them" do
    {:ok, state} = OptionsHandler.handle(<<0::little-32, 9::little-32>>, @state)

    assert options(CombatLogDisables, <<4, 0, 0, 0>>, state) == %{
             0 => 9,
             :combat_log_disables => 4
           }
  end
end
