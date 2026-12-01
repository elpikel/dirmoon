defmodule DirmoonWeb.Results.SitePage do
  @moduledoc """
  The line saying whether an Existing Site has a page for a Niche, the same
  wherever the results screen shows the Niche: nothing until the site's pages
  are matched, then the page's address or that there is none yet.
  """
  use DirmoonWeb, :html

  alias Dirmoon.WebPage.WebAddress

  attr :id, :string, required: true
  attr :site_page, :any, required: true, doc: "the address of the site's page for the Niche, nil for none, :unknown"
  attr :linked, :boolean, default: false, doc: "whether a web address links to the page; false inside another link"
  attr :class, :string, default: nil

  @doc "The site's page for a Niche, or that it has none yet."
  def line(%{site_page: :unknown} = assigns), do: ~H""

  def line(assigns) do
    ~H"""
    <span id={@id} data-part="site-page" class={["min-w-0 break-words text-on-app-2", @class]}>
      <%= cond do %>
        <% is_nil(@site_page) -> %>
          No page yet: your site has no page about this topic.
        <% @linked and WebAddress.acceptable?(@site_page) -> %>
          You have a page:
          <.link
            href={@site_page}
            target="_blank"
            rel="noopener noreferrer nofollow"
            data-part="site-page-address"
            class="break-all text-on-app underline decoration-app-line-strong underline-offset-2 transition-colors duration-150 hover:decoration-accent"
          >
            {@site_page}
          </.link>
        <% true -> %>
          You have a page: <span data-part="site-page-address" class="break-all">{@site_page}</span>
      <% end %>
    </span>
    """
  end
end
