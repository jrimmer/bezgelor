defmodule BezgelorPortalWeb.SiteImagesTest do
  @moduledoc """
  The website's pictures come from a folder outside the repository (`BEZGELOR_SITE_IMAGES_DIR`), named by
  convention, with no manifest. The home page's opening picture changes on every load; an empty or
  missing folder leaves every page whole, with its gradients. Changes the environment, so not async.
  """
  use BezgelorPortalWeb.ConnCase, async: false
  @moduletag :no_client_data

  alias BezgelorPortalWeb.SiteImages

  setup do
    dir = Path.join(System.tmp_dir!(), "site-images-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous = System.get_env("BEZGELOR_SITE_IMAGES_DIR")
    System.put_env("BEZGELOR_SITE_IMAGES_DIR", dir)

    on_exit(fn ->
      if previous,
        do: System.put_env("BEZGELOR_SITE_IMAGES_DIR", previous),
        else: System.delete_env("BEZGELOR_SITE_IMAGES_DIR")

      File.rm_rf!(dir)
    end)

    {:ok, dir: dir}
  end

  defp put_image(dir, name, bytes \\ "RIFF0000WEBP"), do: File.write!(Path.join(dir, name), bytes)

  defp hero_of(html) do
    case Regex.run(~r/<section id="hero"[^>]*data-hero="([^"]+)"/, html) do
      [_, url] -> url
      nil -> nil
    end
  end

  describe "the hero rotation" do
    test "takes every hero-* picture, in name order, and nothing else", %{dir: dir} do
      for name <-
            ~w(hero-b.webp hero-a.jpg card-races.webp hero-notes.txt Hero-c.webp .hero-d.webp),
          do: put_image(dir, name)

      File.mkdir_p!(Path.join(dir, "hero-folder.webp"))

      assert SiteImages.heroes() == ~w(hero-a.jpg hero-b.webp)
    end

    test "two loads in a row show different pictures", %{conn: conn, dir: dir} do
      for name <- ~w(hero-a.webp hero-b.webp hero-c.webp), do: put_image(dir, name)

      urls = for _ <- 1..6, do: conn |> get("/") |> html_response(200) |> hero_of()

      assert Enum.all?(urls, &(&1 =~ ~r{^/media/hero-[abc]\.webp\?v=\d+$}))
      for [a, b] <- Enum.chunk_every(urls, 2, 1, :discard), do: refute(a == b)
      assert urls |> Enum.uniq() |> length() == 3
    end

    test "the picture is a background of the hero box, so it cannot shift the layout", %{
      conn: conn,
      dir: dir
    } do
      put_image(dir, "hero-a.webp")
      html = conn |> get("/") |> html_response(200)

      assert html =~
               ~r{<section id="hero" class="site-hero" style="--hero-img: url\(/media/hero-a\.webp\?v=\d+\)"}

      refute html =~ ~r{<img[^>]+/media/}
    end
  end

  describe "the opening picture's shape and focus" do
    # The first bytes of each format, as far as the header that gives the size.
    @png <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 13::32, "IHDR", 1920::32, 940::32, 8, 2, 0, 0, 0>>
    @webp_vp8x <<"RIFF", 0::32, "WEBP", "VP8X", 10::little-32, 0::32, 1599::little-24, 782::little-24>>
    @webp_vp8 <<"RIFF", 0::32, "WEBP", "VP8 ", 0::32, 0::24, 0x9D, 0x01, 0x2A, 1920::little-16,
                886::little-16>>
    @webp_vp8l <<"RIFF", 0::32, "WEBP", "VP8L", 0::32, 0x2F,
                 Bitwise.bor(1190, Bitwise.bsl(528, 14))::little-32>>
    @jpeg <<0xFF, 0xD8, 0xFF, 0xE0, 16::16, 0::112, 0xFF, 0xC0, 17::16, 8, 1200::16, 1920::16, 3>>

    test "reads each format's width and height from the file's header", %{dir: dir} do
      for {name, bytes, size} <- [
            {"a.png", @png, {1920, 940}},
            {"b.webp", @webp_vp8x, {1600, 783}},
            {"c.webp", @webp_vp8, {1920, 886}},
            {"d.webp", @webp_vp8l, {1191, 529}},
            {"e.jpg", @jpeg, {1920, 1200}},
            {"f.webp", "RIFF0000WEBP", nil},
            {"g.avif", "....ftypavif", nil}
          ] do
        put_image(dir, name, bytes)
        assert SiteImages.dimensions(Path.join(dir, name)) == size, name
      end

      assert SiteImages.dimensions(Path.join(dir, "missing.webp")) == nil
    end

    test "a name ending in -focus-<x>-<y> sets the point kept in view" do
      assert SiteImages.focus("hero-thayd-focus-30-20.webp") == "30% 20%"
      assert SiteImages.focus("hero-thayd-focus-100-0.jpg") == "100% 0%"
      assert SiteImages.focus("hero-thayd.webp") == nil
      assert SiteImages.focus("hero-thayd-focus-130-20.webp") == nil
      assert SiteImages.focus("hero-thayd-focus-30.webp") == nil
    end

    test "the home page carries the picture's shape (phones show all of it) and its focus", %{
      conn: conn,
      dir: dir
    } do
      put_image(dir, "hero-a-focus-40-25.png", @png)
      html = conn |> get("/") |> html_response(200)

      assert html =~
               ~r{style="--hero-img: url\(/media/hero-a-focus-40-25\.png\?v=\d+\); --hero-ratio: 1920 / 940; --hero-pos: 40% 25%"}

      assert SiteImages.hero() |> Map.take([:ratio, :focus]) == %{ratio: {1920, 940}, focus: "40% 25%"}
    end
  end

  describe "an empty or missing folder" do
    test "leaves the home page whole, with its gradients and no picture links", %{
      conn: conn,
      dir: dir
    } do
      File.rm_rf!(dir)
      assert SiteImages.heroes() == []
      assert SiteImages.hero() == nil
      assert SiteImages.url("card-races") == nil

      for path <- ~w(/ /features /community/release-notes /news) do
        html = conn |> get(path) |> html_response(200)
        refute html =~ "/media/", path
        refute html =~ "--hero-img", path
        refute html =~ "--site-header-img", path
      end

      html = conn |> get("/") |> html_response(200)
      assert html =~ ~s(<section id="hero" class="site-hero")
      assert html =~ "Planet Nexus"
      assert html =~ "Free. No subscription, no real-money shop."
    end

    test "the slots that have a picture use it, the others keep their gradient", %{
      conn: conn,
      dir: dir
    } do
      put_image(dir, "card-combat.webp")
      put_image(dir, "header.jpg")
      html = conn |> get("/") |> html_response(200)

      assert length(Regex.scan(~r/--card-img: url\(\/media\/card-[a-z]+\.webp/, html)) == 1
      assert html =~ ~r{--card-img: url\(/media/card-combat\.webp\?v=\d+\)}
      assert html =~ ~r{--site-header-img: url\(/media/header\.jpg\?v=\d+\)}
      refute html =~ "--hero-img"
    end
  end

  describe "/media" do
    test "serves a picture of the folder with its type and a day's caching", %{
      conn: conn,
      dir: dir
    } do
      put_image(dir, "hero-a.webp", "webp-bytes")
      put_image(dir, "card-races.png", "png-bytes")

      conn1 = get(conn, "/media/hero-a.webp")
      assert response(conn1, 200) == "webp-bytes"
      assert get_resp_header(conn1, "content-type") == ["image/webp"]
      assert get_resp_header(conn1, "cache-control") == ["public, max-age=86400"]

      assert conn |> get("/media/card-races.png") |> response_content_type(:png)
    end

    test "answers 404 for anything else: missing pictures, other names, paths out of the folder",
         %{conn: conn, dir: dir} do
      put_image(dir, "hero-a.webp")
      File.write!(Path.join(Path.dirname(dir), "secret.webp"), "x")
      on_exit(fn -> File.rm(Path.join(Path.dirname(dir), "secret.webp")) end)

      for path <-
            ~w(/media/hero-b.webp /media/Hero-a.webp /media/hero-a.exe /media/.hero-a.webp /media/..%2Fsecret.webp /media/%2E%2E%2Fsecret.webp) do
        assert conn |> get(path) |> response(404), path
      end

      File.rm_rf!(dir)
      assert conn |> get("/media/hero-a.webp") |> response(404)
    end
  end

  test "without the environment variable the folder is under the user's data directory" do
    System.delete_env("BEZGELOR_SITE_IMAGES_DIR")
    assert SiteImages.dir() |> String.ends_with?("bezgelor/site-images")
  end
end
