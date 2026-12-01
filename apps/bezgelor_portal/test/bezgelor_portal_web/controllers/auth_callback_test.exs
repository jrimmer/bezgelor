defmodule BezgelorPortalWeb.AuthCallbackTest do
  @moduledoc """
  The end of a website sign-in (AuthController.callback/2): a POST of a short-lived signed
  token from the sign-in or two-factor page. The token never travels in a URL (production
  report 21 stored a sign-in URL with an e-mail address and a token), so there is no GET route.
  """
  use BezgelorPortalWeb.ConnCase, async: false
  @moduletag :database

  alias BezgelorDb.{Accounts, Repo}

  setup do
    owner = Ecto.Adapters.SQL.Sandbox.start_owner!(BezgelorDb.Repo, shared: true)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(owner) end)

    {:ok, account} =
      Accounts.create_account(
        "cb#{System.unique_integer([:positive])}@example.invalid",
        "hunter22hunter"
      )

    {:ok, account: account}
  end

  defp sign(salt, data, opts \\ []),
    do: Phoenix.Token.sign(BezgelorPortalWeb.Endpoint, salt, data, opts)

  defp callback(params), do: post(build_conn(), ~p"/auth/callback", params)

  test "a valid login token signs the account in", %{account: account} do
    conn = callback(%{"login_token" => sign("login_token", {account.id, account.email})})
    assert redirected_to(conn) == ~p"/dashboard"
    assert get_session(conn, :current_account_id) == account.id
  end

  test "a login token is refused when the account's address changed", %{account: account} do
    token = sign("login_token", {account.id, account.email})

    account
    |> Ecto.Changeset.change(email: "changed#{account.id}@example.invalid")
    |> Repo.update!()

    conn = callback(%{"login_token" => token})
    assert redirected_to(conn) == ~p"/login"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid login attempt."
    refute get_session(conn, :current_account_id)
  end

  test "an expired token, a token of the other kind or the old bare-id format is refused", %{
    account: account
  } do
    old = System.system_time(:second) - 120

    for params <- [
          %{"login_token" => sign("login_token", {account.id, account.email}, signed_at: old)},
          %{"login_token" => sign("totp_verified_login", account.id)},
          %{"login_token" => sign("login_token", account.id)},
          %{"totp_token" => sign("totp_verified_login", account.id, signed_at: old)},
          %{"totp_token" => sign("login_token", {account.id, account.email})},
          %{"login_token" => "forged"}
        ] do
      conn = callback(params)
      assert redirected_to(conn) == ~p"/login", inspect(params)
      refute get_session(conn, :current_account_id), inspect(params)
    end
  end

  test "a valid two-factor token signs the account in", %{account: account} do
    conn = callback(%{"totp_token" => sign("totp_verified_login", account.id)})
    assert redirected_to(conn) == ~p"/dashboard"
    assert get_session(conn, :current_account_id) == account.id
  end

  test "no token, or the old e-mail and totp_verified parameters, is refused", %{account: account} do
    old_login = %{"email" => account.email, "token" => sign("login_token", account.id)}

    old_totp = %{
      "totp_verified" => "#{account.id}",
      "token" => sign("totp_verified_login", account.id)
    }

    for params <- [%{}, old_login, old_totp] do
      conn = callback(params)
      assert redirected_to(conn) == ~p"/login"
      refute get_session(conn, :current_account_id)
    end
  end

  test "there is no GET route: a token in a URL is never accepted", %{account: account} do
    token = sign("login_token", {account.id, account.email})

    conn = get(build_conn(), "/auth/callback?login_token=#{token}")
    assert conn.status == 404
    # (an unknown path may not fetch the session at all)
    refute Map.get(conn.private[:plug_session] || %{}, "current_account_id")
  end
end
