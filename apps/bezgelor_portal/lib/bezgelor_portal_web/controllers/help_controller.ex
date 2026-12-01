defmodule BezgelorPortalWeb.HelpController do
  @moduledoc """
  Public, read-only player guides (`/help`): the allowlisted pages of
  `docs/players` (`BezgelorPortalWeb.PlayerDocs`).
  """
  use BezgelorPortalWeb, :controller

  alias BezgelorPortalWeb.PlayerDocs

  def index(conn, _params) do
    conn
    |> assign(:page_title, "Help")
    |> assign(:meta_description, "Guides for Bezgelor players: reporting a bug, getting unstuck, asking why something does not work, and sharing what you remember of the original game.")
    |> render(:index, current_account: conn.assigns[:current_account], pages: PlayerDocs.pages())
  end

  def show(conn, %{"slug" => slug}) do
    case PlayerDocs.page(slug) do
      %{path: path} when path != "/help/" <> slug ->
        redirect(conn, to: path)

      nil ->
        conn
        |> put_status(:not_found)
        |> put_view(html: BezgelorPortalWeb.ErrorHTML)
        |> render("404.html")

      page ->
        conn
        |> assign(:page_title, "#{page.title} · Help")
        |> assign(:meta_description, page.summary)
        |> render(:show, current_account: conn.assigns[:current_account], page: page)
    end
  end
end
