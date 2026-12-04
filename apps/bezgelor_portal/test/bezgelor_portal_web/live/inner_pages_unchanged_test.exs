defmodule BezgelorPortalWeb.InnerPagesUnchangedTest do
  @moduledoc """
  The public website's redesign stops at the public pages: the signed-in pages (dashboard, characters,
  Holotable) and the admin pages keep their own layout, navbar, themes and look. None of the public
  layout's markers (the `.site` scope, its header, status line, fonts or pictures) reach them.
  """
  use BezgelorPortalWeb.AdminLiveCase, async: false
  @moduletag :no_client_data

  @public_markers [
    ~s(class="site ),
    ~s(class="site-bar"),
    ~s(class="site-status"),
    ~s(id="current-release"),
    "navbar-gaming",
    "footer-gaming",
    "/media/",
    "--site-header-img"
  ]

  for path <- ~w(/dashboard /characters /settings /holotable /admin) do
    test "#{path} keeps the signed-in layout and none of the public look", %{conn: conn} do
      html = conn |> get(unquote(path)) |> html_response(200)

      # the signed-in navbar: daisyUI bar, the overlapping logo, the theme switch
      assert html =~
               ~s(<header class="navbar bg-base-100 shadow-sm px-4 sm:px-6 lg:px-8 relative z-40">)

      assert html =~ ~s(class="logo-overlap-img")
      assert html =~ ~s(data-phx-theme="dark")
      assert html =~ ~s(<body class="min-h-screen bg-base-200">)

      for marker <- @public_markers, do: refute(html =~ marker, "#{unquote(path)} has #{marker}")
    end
  end
end
