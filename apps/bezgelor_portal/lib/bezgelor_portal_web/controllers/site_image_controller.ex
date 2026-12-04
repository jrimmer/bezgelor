defmodule BezgelorPortalWeb.SiteImageController do
  @moduledoc """
  `/media/<file>`: a picture of the public website, from the folder outside the repository
  (`BezgelorPortalWeb.SiteImages`). Only names that follow the folder's convention are served; anything
  else, and any picture the folder does not have, is a 404.
  """
  use BezgelorPortalWeb, :controller

  alias BezgelorPortalWeb.SiteImages

  def show(conn, %{"file" => file}) do
    case SiteImages.path(file) do
      {:ok, path} ->
        conn
        |> put_resp_content_type(SiteImages.content_type(file), nil)
        # The page links each picture with its modification time, so a day in any cache is safe.
        |> put_resp_header("cache-control", "public, max-age=86400")
        |> send_file(200, path)

      :error ->
        send_resp(conn, :not_found, "No such picture.")
    end
  end
end
