defmodule BezgelorPortalWeb.HolotableLive.Index do
  @moduledoc "Holotable's front page: the instances with a map (`docs/design/holotable.md`)."
  use BezgelorPortalWeb, :live_view

  alias BezgelorPortal.Holotable

  @headings [
    dungeon: "Dungeons",
    raid: "Raids",
    adventure: "Adventures",
    expedition: "Expeditions"
  ]

  @impl true
  def mount(_params, _session, socket) do
    instances = Enum.group_by(Holotable.instances(), & &1.kind)

    groups =
      for {kind, heading} <- @headings, list = instances[kind], do: {kind, heading, list}

    {:ok, assign(socket, page_title: "Holotable", groups: groups)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="ht-index" class="ht-page space-y-10" phx-hook="HolotableDrafts">
      <header>
        <h1 class="text-2xl font-bold">Holotable</h1>
        <p id="ht-tagline" class="text-base-content/70">
          <span class="italic">“Little thing called cartography, people. Look into it.”</span>
          - A holographic cab driver
        </p>
        <p class="mt-3">
          Pick an instance to see what this server places on its map. Fix what is wrong and propose it as a
          pull request.
        </p>
      </header>

      <section :for={{kind, heading, instances} <- @groups} id={"ht-kind-#{kind}"} class="space-y-4">
        <h2 class="flex items-center gap-3 border-b-2 border-base-300 pb-2 text-xl font-bold">
          {heading}
          <span class="badge badge-neutral badge-sm">{length(instances)}</span>
        </h2>
        <ul class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li :for={instance <- instances}>
            <.link
              navigate={~p"/holotable/#{instance.slug}"}
              class="card h-full border border-base-300 bg-base-100 shadow hover:border-primary hover:shadow-lg"
            >
              <div class="card-body gap-1 p-4">
                <h3 class="flex flex-wrap items-center gap-2 font-semibold">
                  {instance.name}
                  <span class="badge badge-sm badge-success" data-ht-draft={instance.slug} hidden>
                    draft here
                  </span>
                </h3>
                <p class="text-sm text-base-content/60">
                  {count(instance.levels, "map level")}, {count(instance.spawns, "spawn")}
                </p>
              </div>
            </.link>
          </li>
        </ul>
      </section>
    </div>
    """
  end

  defp count(1, noun), do: "1 #{noun}"
  defp count(n, noun), do: "#{n} #{noun}s"
end
