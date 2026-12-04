defmodule BezgelorPortalWeb.PageControllerTest do
  use BezgelorPortalWeb.ConnCase
  @moduletag :no_client_data

  # The portal is a public website (since the "gaming website" redesign); the home
  # page needs no login. Account and admin pages are behind it.
  test "GET / shows the public home page without logging in", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "a free community project rebuilding WildStar&#39;s server"
  end

  test "the dashboard redirects an anonymous visitor to the login", %{conn: conn} do
    conn = get(conn, ~p"/dashboard")
    assert redirected_to(conn) == ~p"/login"
  end
end
