defmodule BezgelorWorld.BugReport.LogBufferTest do
  @moduledoc """
  Which log lines a bug report may keep: the character's own lines and the game server's
  warnings, never a line from the website, the login server, Phoenix or Plug (production report
  21 stored the portal's navigate warning, a sign-in URL with an e-mail address and a token).
  """
  use ExUnit.Case, async: false

  alias BezgelorWorld.BugReport.LogBuffer

  require Logger

  defp event(level, text, meta), do: %{level: level, msg: {:string, text}, meta: meta}

  defp mfa(module), do: %{mfa: {module, :some_function, 1}}

  defp stored?(text, character_id \\ nil) do
    since = System.system_time(:microsecond) - 5_000_000

    Enum.any?(
      LogBuffer.lines(character_id, since_us: since, limit: 4_000),
      &String.contains?(&1.text, text)
    )
  end

  defp tag, do: "t#{System.unique_integer([:positive])}"

  test "the portal's navigate warning with a sign-in URL is not stored" do
    t = tag()

    url =
      ~s(#{t} navigate event to "https://example.test/auth/callback?email=someone%40example.com&token=SFMyNTY.abc" failed because the URL does not point to a LiveView)

    LogBuffer.log(event(:warning, url, mfa(Phoenix.LiveView.Channel)), %{})
    LogBuffer.log(event(:warning, url, mfa(BezgelorPortalWeb.LoginLive)), %{})
    refute stored?(t)
  end

  test "a login (STS) server warning is not stored, even with a character id" do
    t = tag()

    LogBuffer.log(
      event(
        :warning,
        "#{t} [STS] Invalid client proof M1",
        mfa(BezgelorAuth.Sts.Handler.AuthHandler)
      ),
      %{}
    )

    LogBuffer.log(
      event(
        :info,
        "#{t} [STS] tagged",
        Map.put(mfa(BezgelorAuth.Sts.Session), :character_id, 41)
      ),
      %{}
    )

    refute stored?(t)
    refute stored?(t, 41)
  end

  test "a game warning and a character's own info line are stored" do
    t = tag()

    LogBuffer.log(
      event(
        :warning,
        "#{t} PackedWorldHandler: no handler",
        mfa(BezgelorProtocol.Handler.PackedWorldHandler)
      ),
      %{}
    )

    LogBuffer.log(
      event(:info, "#{t} [Quest] mine", Map.put(mfa(BezgelorWorld.Quest), :character_id, 42)),
      %{}
    )

    assert stored?("#{t} PackedWorldHandler")
    assert stored?("#{t} [Quest] mine", 42)
  end

  test "a warning with no logging module, or from another application, is not stored" do
    t = tag()
    LogBuffer.log(event(:warning, "#{t} crash report", %{}), %{})
    LogBuffer.log(event(:warning, "#{t} database warning", mfa(BezgelorDb.Accounts)), %{})
    refute stored?(t)
  end

  test "a warning logged through Logger from game code carries its module and is stored" do
    t = tag()
    Logger.warning("#{t} [Zone] a server-side warning")
    Process.sleep(50)
    assert stored?(t)
  end

  test "keep?/3 in short" do
    refute LogBuffer.keep?(:debug, 1, BezgelorWorld.Quest)
    assert LogBuffer.keep?(:info, 1, BezgelorWorld.Quest)
    assert LogBuffer.keep?(:info, 1, nil)
    refute LogBuffer.keep?(:info, nil, BezgelorWorld.Quest)
    assert LogBuffer.keep?(:error, nil, BezgelorCore.Entity)
    assert LogBuffer.keep?(:warning, nil, BezgelorData.Store)
    refute LogBuffer.keep?(:warning, nil, Plug.Conn)
    refute LogBuffer.keep?(:warning, 1, BezgelorPortal.Auth)
    refute LogBuffer.keep?(:warning, nil, BezgelorApi.Router)
  end
end
