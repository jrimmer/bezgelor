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

  attr :entry, :map, required: true

  # One release as a card (the release notes page shows it open or inside the "Earlier releases" block).
  defp release_entry(assigns) do
    ~H"""
    <article id={"release-#{@entry.date}"} class="card-gaming p-6 md:p-8">
      <header class="flex flex-wrap items-baseline gap-x-4 gap-y-1 border-b border-[var(--gaming-cyan)]/30 pb-4">
        <span :if={@entry.version} class="text-4xl font-bold text-white">{@entry.version}</span>
        <div class="flex-1 min-w-48">
          <h2 class="text-xl font-bold text-white">{@entry.title}</h2>
          <time datetime={@entry.date} class="text-sm text-white/60">
            {release_date(@entry.date)}
          </time>
        </div>
      </header>

      <section :for={section <- @entry.sections} class="mt-6">
        <h3 class={["flex items-center gap-2 text-lg font-bold mb-2", section_tone(section.key)]}>
          <.icon name={section_icon(section.key)} class="size-5 shrink-0" />
          {section.label}
        </h3>
        <ul class="list-disc pl-6 space-y-2 text-white/80">
          <li :for={item <- section.items}>
            <span
              :if={item.field_kit}
              class="mr-1 whitespace-nowrap rounded border border-white/20 px-2 py-0.5 text-xs text-white/60"
            >Field Kit {item.field_kit}</span>
            {item.text}
            <%!-- The text sits right against the tag's edges: a space inside the tag lets the line break
                 after its left border and leave a sliver of the pill at the end of the line. --%>
            <span
              :if={item.credit}
              class="ml-1 whitespace-nowrap rounded-full border border-white/20 px-2 py-0.5 text-xs text-white/60"
            >{item.credit}</span>
          </li>
        </ul>
      </section>
    </article>
    """
  end
end
