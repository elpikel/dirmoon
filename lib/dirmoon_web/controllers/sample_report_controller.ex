defmodule DirmoonWeb.SampleReportController do
  @moduledoc """
  Serves the sample report: finished HTML files in `priv/sample_report_pages`,
  made once from a real research and sharing no code with the app.
  `/sample-report` is `index.html`; `/sample-report/<page>` is `<page>.html`.
  Anything else is not found.
  """
  use DirmoonWeb, :controller

  @page_name ~r/\A[a-z0-9-]+\z/

  def show(conn, params) do
    page = Map.get(params, "page", "index")
    path = Path.join(pages_dir(), page <> ".html")

    if Regex.match?(@page_name, page) and File.regular?(path) do
      conn
      |> put_resp_content_type("text/html")
      |> put_resp_header("cache-control", "public, max-age=3600")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not Found")
    end
  end

  defp pages_dir, do: Application.app_dir(:dirmoon, "priv/sample_report_pages")
end
