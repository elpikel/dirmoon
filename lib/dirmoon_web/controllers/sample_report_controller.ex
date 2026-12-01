defmodule DirmoonWeb.SampleReportController do
  @moduledoc """
  The sample report's pages (`DirmoonWeb.SampleReportHTML`): fixed pages in
  the site's shared layout, public, with nothing read from the database.
  `/business-validation-report/<sample>` is the sample's first page and
  `/business-validation-report/<sample>/<page>` each other one;
  `/business-validation-report` and the older `/sample-report` lead to the
  first page. Anything else is not found.
  """
  use DirmoonWeb, :controller

  alias DirmoonWeb.SampleReportHTML

  @doc "The address of the sample's first page, for the links that lead to the sample report."
  def first_sample_path, do: "/business-validation-report/#{SampleReportHTML.sample()}"

  def index(conn, _params), do: conn |> put_status(:moved_permanently) |> redirect(to: first_sample_path())

  def show(conn, %{"sample" => sample} = params) do
    name = Map.get(params, "page", "index")

    case sample == SampleReportHTML.sample() && SampleReportHTML.page(name) do
      %{template: template} = page ->
        render(conn, template,
          page_title: page.title,
          meta_description: page.description,
          canonical_url: DirmoonWeb.Endpoint.url() <> page_path(name),
          share_image_alt: SampleReportHTML.share_image_alt(),
          structured_data: SampleReportHTML.structured_data(page, DirmoonWeb.Endpoint.url())
        )

      _no_page ->
        conn |> put_status(:not_found) |> put_view(html: DirmoonWeb.ErrorHTML) |> render(:"404")
    end
  end

  @doc "The address of the page called `name` (`\"index\"` is the first page)."
  def page_path("index"), do: first_sample_path()
  def page_path(name), do: first_sample_path() <> "/" <> name
end
