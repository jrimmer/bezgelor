defmodule BezgelorPortalWeb.SiteLinksTest do
  @moduledoc """
  Every internal link and asset of the public website resolves: starting at the home page, signed out,
  each page's links (`href`), sources (`src`, `srcset`), form addresses and the pictures in its inline
  styles are fetched in turn, and each answers 200 or a redirect. The built bundle under /assets is
  left out (it is built separately; its source is checked by SiteStyleTest). Runs with a picture in
  every slot of the picture folder, so the /media addresses are followed too. Not async: it sets the
  folder's environment variable.
  """
  use BezgelorPortalWeb.ConnCase, async: false
  @moduletag :no_client_data

  @slots ~w(hero-a hero-b card-races card-classes card-combat card-housing card-paths card-dungeons
            band-play band-final header)
  @skip ~r{^/(logout|auth/|assets/|live/|phoenix/)}
  @max 2500

  setup do
    dir = Path.join(System.tmp_dir!(), "site-links-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    for slot <- @slots, do: File.write!(Path.join(dir, slot <> ".webp"), "RIFF0000WEBP")
    previous = System.get_env("BEZGELOR_SITE_IMAGES_DIR")
    System.put_env("BEZGELOR_SITE_IMAGES_DIR", dir)

    on_exit(fn ->
      if previous,
        do: System.put_env("BEZGELOR_SITE_IMAGES_DIR", previous),
        else: System.delete_env("BEZGELOR_SITE_IMAGES_DIR")

      File.rm_rf!(dir)
    end)

    :ok
  end

  defp internal(url, from) do
    uri = URI.merge(URI.parse("http://site.test" <> from), url)

    if uri.host == "site.test" and uri.scheme in ["http", "https"] do
      path = uri.path || "/"
      if uri.query, do: path <> "?" <> uri.query, else: path
    end
  end

  defp links(html) do
    doc = LazyHTML.from_document(html)

    attrs = fn selector, attr ->
      doc |> LazyHTML.query(selector) |> LazyHTML.attribute(attr)
    end

    srcset =
      attrs.("[srcset]", "srcset")
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&(&1 |> String.trim() |> String.split(" ") |> hd()))

    styles =
      attrs.("[style]", "style")
      |> Enum.flat_map(&Regex.scan(~r/url\(\s*['"]?([^'")]+)/, &1, capture: :all_but_first))
      |> List.flatten()

    Enum.map(attrs.("a[href]", "href"), &{:page, &1}) ++
      Enum.map(
        attrs.("link[href]", "href") ++ attrs.("[src]", "src") ++ srcset ++ styles,
        &{:asset, &1}
      ) ++
      Enum.map(attrs.("form[action]", "action"), &{:form, &1})
  end

  test "every internal link and asset reachable from the home page answers", %{conn: conn} do
    {seen, problems} = crawl(conn, [{:page, "/", "(start)"}], MapSet.new(), [])

    assert MapSet.size(seen) > 50, "the crawl reached only #{MapSet.size(seen)} addresses"
    assert MapSet.member?(seen, "/community/release-notes")
    assert Enum.any?(seen, &String.starts_with?(&1, "/media/hero-"))

    assert problems == [],
           "addresses that did not answer:\n" <>
             Enum.map_join(problems, "\n", fn {status, path, from} ->
               "  #{status} #{path} (from #{from})"
             end)
  end

  defp form_route?(path) do
    [path | _] = String.split(path, "?")

    Enum.any?(["GET", "POST"], fn method ->
      match?(%{}, Phoenix.Router.route_info(BezgelorPortalWeb.Router, method, path, "site.test"))
    end)
  end

  defp crawl(_conn, [], seen, problems), do: {seen, Enum.reverse(problems)}

  defp crawl(conn, [{kind, path, from} | rest], seen, problems) do
    cond do
      MapSet.size(seen) >= @max or MapSet.member?(seen, path) or Regex.match?(@skip, path) ->
        crawl(conn, rest, seen, problems)

      # A form's address is not fetched (that would submit it): it must be a route of the router.
      kind == :form ->
        problems = if form_route?(path), do: problems, else: [{"no route", path, from} | problems]
        crawl(conn, rest, MapSet.put(seen, path), problems)

      true ->
        seen = MapSet.put(seen, path)
        response = conn |> recycle() |> get(path)
        status = response.status

        {found, problems} =
          cond do
            status == 200 and kind == :page and
                match?(["text/html" <> _], get_resp_header(response, "content-type")) ->
              found =
                Enum.flat_map(links(response.resp_body), fn {k, url} ->
                  case url |> String.replace(~r/#.*$/, "") |> internal(path) do
                    nil -> []
                    next -> [{k, next, path}]
                  end
                end)

              {found, problems}

            status == 200 ->
              {[], problems}

            status in 300..399 ->
              {[], problems}

            true ->
              {[], [{status, path, from} | problems]}
          end

        crawl(conn, rest ++ found, seen, problems)
    end
  end
end
