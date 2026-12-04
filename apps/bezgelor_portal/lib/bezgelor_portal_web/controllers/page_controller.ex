defmodule BezgelorPortalWeb.PageController do
  use BezgelorPortalWeb, :controller

  alias BezgelorPortalWeb.{News, PageHTML, ServerStatus, SiteImages}

  @doc """
  Renders the homepage, with the live server status (in the header), the newest three news posts
  (the same list as `/news`) and the opening picture of this page load (`SiteImages.hero/0`).
  """
  def home(conn, _params) do
    conn
    |> assign(:page_title, "A community server for WildStar")
    |> assign(:meta_description, PageHTML.hero_subtitle())
    |> render(
      :home,
      current_account: conn.assigns[:current_account],
      server_status: ServerStatus.fetch(),
      release: BezgelorPortalWeb.SiteComponents.current_release(),
      hero: SiteImages.hero(),
      news: News.latest(3)
    )
  end
end
