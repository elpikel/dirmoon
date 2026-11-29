defmodule DirmoonWeb.Controllers.Analytics.WithoutPlausibleTest do
  # Changes the application's config, so it can't run beside other tests.
  use DirmoonWeb.ConnCase, async: false

  alias DirmoonWeb.AnalyticsController

  test "with no Plausible host the script and the event address answer 404 and Plausible is never asked", %{conn: conn} do
    without_plausible_host()
    Req.Test.stub(AnalyticsController, fn _upstream -> flunk("Plausible was asked") end)

    assert conn |> get(~p"/js/stats.js") |> response(404) == ""
    assert conn |> put_req_header("content-type", "text/plain") |> post(~p"/api/event", "{}") |> response(404) == ""
  end

  test "with no Plausible host the landing page loads no analytics script", %{conn: conn} do
    without_plausible_host()

    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("script#plausible-script") |> Enum.count() == 0
  end

  defp without_plausible_host do
    configured = Application.fetch_env!(:dirmoon, AnalyticsController)
    Application.put_env(:dirmoon, AnalyticsController, Keyword.put(configured, :plausible_host, nil))
    on_exit(fn -> Application.put_env(:dirmoon, AnalyticsController, configured) end)
  end
end
