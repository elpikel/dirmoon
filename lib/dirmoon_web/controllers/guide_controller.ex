defmodule DirmoonWeb.GuideController do
  @moduledoc """
  The guides (`DirmoonWeb.GuideHTML`): public pages with fixed text, in the
  site's shared layout, with nothing read from the database. `/guides` lists
  them and `/guides/<guide>` is one guide. Anything else is not found.
  """
  use DirmoonWeb, :controller

  alias DirmoonWeb.GuideHTML

  def index(conn, _params) do
    render(conn, :index,
      guides: GuideHTML.guides(),
      page_title: GuideHTML.index_title(),
      meta_description: GuideHTML.index_description(),
      canonical_url: url(~p"/guides"),
      share_image_alt: GuideHTML.share_image_alt(),
      structured_data: GuideHTML.index_structured_data(DirmoonWeb.Endpoint.url())
    )
  end

  def show(conn, %{"guide" => slug}) do
    case GuideHTML.guide(slug) do
      %{template: template} = guide ->
        render(conn, template,
          guide: guide,
          other_guides: List.delete(GuideHTML.guides(), guide),
          page_title: guide.title,
          meta_description: guide.description,
          canonical_url: url(~p"/guides/#{guide.slug}"),
          share_image_alt: GuideHTML.share_image_alt(),
          structured_data: GuideHTML.structured_data(guide, DirmoonWeb.Endpoint.url())
        )

      nil ->
        conn |> put_status(:not_found) |> put_view(html: DirmoonWeb.ErrorHTML) |> render(:"404")
    end
  end
end
