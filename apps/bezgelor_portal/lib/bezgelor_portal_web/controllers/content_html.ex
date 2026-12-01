defmodule BezgelorPortalWeb.ContentHTML do
  @moduledoc """
  This module contains pages rendered by ContentController.
  """
  use BezgelorPortalWeb, :html

  embed_templates "content_html/*"

  # The release notes page: each section's icon and colour. The class names are written out whole
  # so that the stylesheet build keeps them.
  defp section_icon(:new), do: "hero-sparkles"
  defp section_icon(:improved), do: "hero-arrow-up-circle"
  defp section_icon(:fixed), do: "hero-wrench-screwdriver"

  defp section_tone(:new), do: "text-violet-300"
  defp section_tone(:improved), do: "text-sky-300"
  defp section_tone(:fixed), do: "text-emerald-300"

  # "2026-11-30" as "30 November 2026".
  defp release_date(date), do: date |> Date.from_iso8601!() |> Calendar.strftime("%-d %B %Y")
end
