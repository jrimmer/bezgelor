defmodule BezgelorProtocol.Handler.LogoutCountdownTest do
  use ExUnit.Case, async: false

  alias BezgelorProtocol.Handler.LogoutHandler

  test "the countdown is 30 seconds outside a capital unless the server sets another" do
    assert LogoutHandler.delay_ms(nil) == 30_000

    Application.put_env(:bezgelor_protocol, :logout_countdown_ms, 0)
    on_exit(fn -> Application.delete_env(:bezgelor_protocol, :logout_countdown_ms) end)

    assert LogoutHandler.delay_ms(nil) == 0
  end
end
