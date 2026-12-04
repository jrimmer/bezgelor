defmodule BezgelorPortalWeb.ErrorHTML do
  @moduledoc """
  This module is invoked by your endpoint in case of errors on HTML requests.

  The 404 and 500 pages are full pages in the site's style (the root layout and
  the gaming layout, rendered by hand because the endpoint renders errors
  without a layout). Any other status falls back to its plain message.

  See config/config.exs.
  """
  use BezgelorPortalWeb, :html

  # Custom error pages
  embed_templates "error_html/*"

  def render("404.html", assigns) do
    error_page(assigns, %{
      status: "404",
      title: "Page not found",
      message: "That page does not exist, or it has moved.",
      tone: "text-[var(--gaming-cyan)]"
    })
  end

  def render("500.html", assigns) do
    error_page(assigns, %{
      status: "500",
      title: "Something went wrong",
      message:
        "Something broke on our side. It has been logged. If it keeps happening, tell us " <>
          if(BezgelorPortalWeb.Community.discord?(), do: "on Discord or in a GitHub issue.", else: "in a GitHub issue."),
      tone: "text-[var(--gaming-orange)]"
    })
  end

  # Fallback for any other error templates
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end

  defp error_page(assigns, info) do
    assigns =
      assigns
      |> Map.take([:current_account])
      |> Map.put_new(:current_account, nil)
      |> Map.merge(%{info: info, flash: %{}, page_title: info.title})

    assigns = Map.put(assigns, :inner_content, error_content(assigns))
    Layouts.root(assigns)
  end

  defp error_content(assigns) do
    ~H"""
    <Layouts.gaming flash={@flash} current_account={@current_account}>
      <section class="hero-gaming hero-sub gaming-bg-hero">
        <div class="hero-gaming-content">
          <p class={["text-7xl font-black", @info.tone]} aria-hidden="true">{@info.status}</p>
          <h1 class="hero-gaming-title text-3xl md:text-4xl mt-4">
            <span class="text-white">{@info.title}</span>
          </h1>
          <p class="hero-gaming-subtitle">{@info.message}</p>
          <div class="hero-gaming-cta">
            <a href="/" class="btn-gaming btn-gaming-primary">Home</a>
            <a href="/features" class="btn-gaming">Features</a>
            <a href="/community/docs" class="btn-gaming">Workshop</a>
          </div>
        </div>
      </section>
    </Layouts.gaming>
    """
  end
end
