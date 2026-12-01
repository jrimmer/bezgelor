defmodule BezgelorPortalWeb.HolotableMapController do
  @moduledoc """
  `/holotable/maps/<folder>.png`: a map level's image, extracted on this server
  from a client (`tools/extract/extract_maps.py`). Only for a signed-in account
  with a verified email, like every Holotable page.
  """
  use BezgelorPortalWeb, :controller

  alias BezgelorData.InstanceMaps
  alias BezgelorDb.Accounts

  def show(conn, %{"file" => file}) do
    account = conn.assigns.current_account

    cond do
      is_nil(account) ->
        redirect(conn, to: ~p"/login")

      not Accounts.email_verified?(account) ->
        send_resp(conn, :forbidden, "Verify your email address to use Holotable.")

      true ->
        with ".png" <- Path.extname(file),
             {:ok, path} <- InstanceMaps.image_path(Path.rootname(file)) do
          conn
          |> put_resp_content_type("image/png", nil)
          # The browser may keep it; no shared cache may, as it is behind the sign-in.
          |> put_resp_header("cache-control", "private, max-age=86400")
          |> send_file(200, path)
        else
          _ -> send_resp(conn, :not_found, "No such map.")
        end
    end
  end
end
