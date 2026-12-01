defmodule DirmoonWeb.Controllers.SampleReport.ShowTest do
  use DirmoonWeb.ConnCase, async: true

  alias DirmoonWeb.SampleReportController

  @sample "coffee-roastery-london"
  @pages_dir Application.app_dir(:dirmoon, "priv/sample_report_pages/coffee-roastery-london")

  test "the landing page's menu links to the sample report", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    link = "#sample-report-link[href='#{SampleReportController.first_sample_path()}']"

    assert html |> LazyHTML.from_document() |> LazyHTML.query(link) |> Enum.count() == 1
  end

  test "the landing page's menu bar stays at the top while the page scrolls, over a covered strip", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-header.sticky.-top-2 #landing-nav") |> Enum.count() == 1
    assert document |> LazyHTML.query("#landing-header > #landing-header-cover.bg-page") |> Enum.count() == 1
  end

  test "the landing page's Pricing link is marked for highlighting while its section is on screen", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing-link[data-nav-section=pricing][href='#pricing']") |> Enum.count() == 1
    assert document |> LazyHTML.query("section#pricing") |> Enum.count() == 1
  end

  test "the plain report address, and the older one, lead to the sample shown first", %{conn: conn} do
    for address <- ["/business-validation-report", "/sample-report"] do
      assert conn |> get(address) |> redirected_to(301) == SampleReportController.first_sample_path()
    end
  end

  test "a sample's first page is served as it is stored", %{conn: conn} do
    conn = get(conn, "/business-validation-report/#{@sample}")

    assert html_response(conn, 200) == File.read!(Path.join(@pages_dir, "index.html"))
    assert get_resp_header(conn, "cache-control") == ["public, max-age=0, must-revalidate"]
    assert get_resp_header(conn, "set-cookie") == []
  end

  test "every stored page is served at its own address, and links only to pages that exist", %{conn: conn} do
    pages = @pages_dir |> File.ls!() |> Enum.map(&Path.rootname/1)

    for page <- pages, page != "index" do
      html = conn |> get("/business-validation-report/#{@sample}/#{page}") |> html_response(200)

      linked =
        html
        |> LazyHTML.from_document()
        |> LazyHTML.query("a[href^='/business-validation-report/#{@sample}/']")
        |> LazyHTML.attribute("href")
        |> Enum.map(&(&1 |> String.split("#") |> hd() |> Path.basename()))

      assert Enum.reject(linked, &(&1 in pages)) == []
    end
  end

  test "an address with no stored page is not found", %{conn: conn} do
    assert conn |> get("/business-validation-report/not-a-sample") |> response(404) == "Not Found"
    assert conn |> get("/business-validation-report/#{@sample}/not-a-page") |> response(404) == "Not Found"
    assert conn |> get("/business-validation-report/Not.A.Sample/index") |> response(404) == "Not Found"
    assert conn |> get("/business-validation-report/#{@sample}/Not.A.Page") |> response(404) == "Not Found"
  end
end
