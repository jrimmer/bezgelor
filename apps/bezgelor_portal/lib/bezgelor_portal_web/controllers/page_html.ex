defmodule BezgelorPortalWeb.PageHTML do
  @moduledoc """
  This module contains pages rendered by PageController.

  See the `page_html` directory for all templates available.
  """
  use BezgelorPortalWeb, :html

  embed_templates "page_html/*"

  # The home page's opening words, in one place: the template shows them and the page's description
  # (PageController) repeats the subtitle. They must never suggest that NCSOFT or Carbine endorse the
  # site; the footer's unofficial-project notice stays on every page.

  @doc "The line above the home page's headline."
  def hero_kicker, do: "Fan-built, open source, unofficial WildStar server."

  @doc "The paragraph under the home page's headline."
  def hero_subtitle do
    "Built by players for players: a free community project rebuilding WildStar's server from what " <>
      "survives. We stay as close to the original as the evidence, and awesomeness, allows."
  end

  # A news post's colour on the home page, from its tone (the same colours as the news page).
  defp stamp_class(:cyan), do: "stamp-cyan"
  defp stamp_class(:orange), do: "stamp-orange"
  defp stamp_class(:magenta), do: "stamp-magenta"
  defp stamp_class(_), do: "stamp-plain"

  defp post_border(:cyan), do: "border-top-color: var(--eldan)"
  defp post_border(:orange), do: "border-top-color: var(--exile)"
  defp post_border(:magenta), do: "border-top-color: var(--gold)"
  defp post_border(_), do: nil

  # The opening picture's custom properties: the picture, its shape (phones show all of it) and the
  # point to keep in view where it is cropped. Nil when there is no picture.
  defp hero_style(nil), do: nil

  defp hero_style(%{url: url, ratio: ratio, focus: focus}) do
    [
      "--hero-img: url(#{url})",
      ratio && "--hero-ratio: #{elem(ratio, 0)} / #{elem(ratio, 1)}",
      focus && "--hero-pos: #{focus}"
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("; ")
  end

  # A home page picture slot: the CSS custom property that carries the picture, or nil when the
  # folder has none (the slot then shows its gradient).
  defp image_style(var, slot) do
    case BezgelorPortalWeb.SiteImages.url(slot) do
      nil -> nil
      url -> "#{var}: url(#{url})"
    end
  end
end
