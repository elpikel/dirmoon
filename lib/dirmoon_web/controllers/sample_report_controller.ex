defmodule DirmoonWeb.SampleReportController do
  @moduledoc """
  Serves the sample reports: finished HTML files in
  `priv/sample_report_pages/<sample>/`, each made once from a real research
  and sharing no code with the app. `/business-validation-report/<sample>` is
  that sample's `index.html` and `/business-validation-report/<sample>/<page>`
  its `<page>.html`; `/business-validation-report` and the older
  `/sample-report` lead to the sample shown first. Anything
  else is not found.
  """
  use DirmoonWeb, :controller

  @first_sample "coffee-roastery-london"
  @name ~r/\A[a-z0-9-]+\z/

  @doc "The address of the sample shown first, for the links that lead to the sample report."
  def first_sample_path, do: "/business-validation-report/#{@first_sample}"

  def index(conn, _params), do: conn |> put_status(:moved_permanently) |> redirect(to: first_sample_path())

  def show(conn, %{"sample" => sample} = params) do
    page = Map.get(params, "page", "index")
    path = Path.join([pages_dir(), sample, page <> ".html"])

    if Regex.match?(@name, sample) and Regex.match?(@name, page) and File.regular?(path) do
      conn
      |> put_resp_content_type("text/html")
      |> put_resp_header("cache-control", "public, max-age=0, must-revalidate")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not Found")
    end
  end

  defp pages_dir, do: Application.app_dir(:dirmoon, "priv/sample_report_pages")
end
