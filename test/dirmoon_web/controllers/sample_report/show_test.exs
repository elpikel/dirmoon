defmodule DirmoonWeb.Controllers.SampleReport.ShowTest do
  use DirmoonWeb.ConnCase, async: true

  alias DirmoonWeb.SampleReportController
  alias DirmoonWeb.SampleReportHTML

  test "the landing page's menu links to the sample report", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    link = "#landing-nav #sample-report-link[href='#{SampleReportController.first_sample_path()}']"

    assert document |> LazyHTML.query(link) |> Enum.count() == 1
    assert document |> LazyHTML.query("#landing-nav [aria-current]") |> Enum.count() == 0
  end

  test "the landing page's menu bar stays at the top while the page scrolls, over a covered strip", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-header.sticky.-top-2 #landing-nav") |> Enum.count() == 1
    assert document |> LazyHTML.query("#landing-header > #landing-header-cover.bg-page") |> Enum.count() == 1
  end

  test "the landing page's section links are marked for highlighting while their section is chosen", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    for {link, section} <- [{"how-it-works-link", "journey"}, {"pricing-link", "pricing"}] do
      assert document |> LazyHTML.query("##{link}[data-nav-section=#{section}][href='##{section}']") |> Enum.count() == 1
      assert document |> LazyHTML.query("section##{section}") |> Enum.count() == 1
    end
  end

  test "the plain report address, and the older one, lead to the sample's first page", %{conn: conn} do
    for address <- ["/business-validation-report", "/sample-report"] do
      assert conn |> get(address) |> redirected_to(301) == SampleReportController.first_sample_path()
    end
  end

  test "every page of the sample is served in the site's layout, with the site's menu marking the report", %{conn: conn} do
    for name <- SampleReportHTML.page_names() do
      path = SampleReportController.page_path(name)
      document = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

      assert {name, count(document, "h1"), count(document, "#sample-report")} == {name, 1, 1}
      assert {name, count(document, "#landing-nav #sample-report-link[aria-current=page]")} == {name, 1}
      assert {name, count(document, "#landing-nav #pricing-link[href='/#pricing']:not([data-nav-section])")} == {name, 1}
      assert {name, count(document, "#landing-nav #how-it-works-link[href='/#journey']")} == {name, 1}

      assert {name, document |> LazyHTML.query("link[rel=canonical]") |> LazyHTML.attribute("href")} ==
               {name, [DirmoonWeb.Endpoint.url() <> path]}
    end
  end

  test "a signed-in visitor sees the sample too", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    assert conn |> get(SampleReportController.first_sample_path()) |> html_response(200) =~ "sample-report"
  end

  test "the sample's pages link only to pages of the sample that exist", %{conn: conn} do
    known = Enum.map(SampleReportHTML.page_names(), &SampleReportController.page_path/1)

    for name <- SampleReportHTML.page_names() do
      links =
        conn
        |> get(SampleReportController.page_path(name))
        |> html_response(200)
        |> LazyHTML.from_document()
        |> LazyHTML.query("#sample-report a[href^='/']")
        |> LazyHTML.attribute("href")
        |> Enum.map(&(&1 |> String.split("#") |> hd()))

      assert {name, Enum.reject(links, &(&1 in known or &1 == "/"))} == {name, []}
    end
  end

  test "each page tells search engines its own title, description and place in the site", %{conn: conn} do
    pages = Enum.map(SampleReportHTML.page_names(), &SampleReportHTML.page/1)

    assert pages |> Enum.map(& &1.title) |> Enum.uniq() |> length() == length(pages)
    assert pages |> Enum.map(& &1.description) |> Enum.uniq() |> length() == length(pages)

    html = conn |> get(SampleReportController.page_path("what-they-type")) |> html_response(200)
    page = SampleReportHTML.page("what-they-type")

    assert html =~ page.title |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
    assert %{"@graph" => graph} = SampleReportHTML.structured_data(page, "https://example.test")
    assert [page.title] == for(%{"@type" => "WebPage", "name" => name} <- graph, do: name)
    assert Enum.any?(graph, &(&1["@type"] == "BreadcrumbList"))
    refute page |> SampleReportHTML.structured_data("https://example.test") |> Jason.encode!() =~ "dirmoon.com"
  end

  test "an address with no page is not found", %{conn: conn} do
    assert conn |> get("/business-validation-report/not-a-sample") |> html_response(404)
    assert conn |> get("/business-validation-report/#{SampleReportHTML.sample()}/not-a-page") |> html_response(404)
  end

  test "the sitemap lists the landing page, every page of the sample and the guides" do
    sitemap = :dirmoon |> Application.app_dir("priv/static/sitemap.xml") |> File.read!() |> LazyHTML.from_fragment()
    locations = sitemap |> LazyHTML.query("url loc") |> Enum.map(&LazyHTML.text/1)
    site = "https://dirmoon.com"

    assert Enum.sort(locations) ==
             Enum.sort([
               site <> "/",
               site <> "/guides"
               | Enum.map(SampleReportHTML.page_names(), &(site <> SampleReportController.page_path(&1))) ++
                   Enum.map(DirmoonWeb.GuideHTML.guides(), &(site <> "/guides/" <> &1.slug))
             ])
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
