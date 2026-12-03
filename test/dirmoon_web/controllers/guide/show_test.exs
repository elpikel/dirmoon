defmodule DirmoonWeb.Controllers.Guide.ShowTest do
  use DirmoonWeb.ConnCase, async: true

  alias Dirmoon.Billing
  alias DirmoonWeb.GuideHTML
  alias DirmoonWeb.OfferDisplay
  alias DirmoonWeb.SampleReportController
  alias DirmoonWeb.SampleReportHTML

  test "the landing page's menu links to the guides", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert count(document, "#landing-nav #guides-link[href='/guides']:not([aria-current])") == 1

    assert classes(document, "#guides-link") -- ["plausible-event-name=Guides", "plausible-event-place=nav"] !=
             classes(document, "#guides-link")
  end

  test "the sample report's menu links to the guides without marking them", %{conn: conn} do
    document =
      conn |> get(SampleReportController.first_sample_path()) |> html_response(200) |> LazyHTML.from_document()

    assert count(document, "#landing-nav #guides-link[href='/guides']:not([aria-current])") == 1
    assert "plausible-event-place=sample-report" in classes(document, "#guides-link")
  end

  test "the list of guides links to every guide, with its title and one line about it", %{conn: conn} do
    document = conn |> get(~p"/guides") |> html_response(200) |> LazyHTML.from_document()

    assert count(document, "h1") == 1
    assert count(document, "#landing-nav #guides-link[aria-current=page]") == 1

    for guide <- GuideHTML.guides() do
      link = LazyHTML.query(document, "#guides #guide-link-#{guide.slug}[href='/guides/#{guide.slug}']")

      assert {guide.slug, Enum.count(link)} == {guide.slug, 1}
      assert LazyHTML.text(link) =~ guide.title
      assert LazyHTML.text(link) =~ guide.summary
      assert "plausible-event-place=guides" in classes(document, "#guide-link-#{guide.slug}")
    end
  end

  test "every guide is served in the site's layout, with the site's menu marking the guides", %{conn: conn} do
    for guide <- GuideHTML.guides() do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()

      assert {guide.slug, count(document, "h1"), count(document, "article#guide")} == {guide.slug, 1, 1}
      assert {guide.slug, count(document, "#landing-nav #guides-link[aria-current=page]")} == {guide.slug, 1}

      assert {guide.slug, count(document, "#landing-nav #pricing-link[href='/#pricing']:not([data-nav-section])")} ==
               {guide.slug, 1}

      assert document |> LazyHTML.query("#guide-lead") |> LazyHTML.text() =~ guide.lead
      assert count(document, "#guide-trail a[href='/']") == 1
      assert count(document, "#guide-trail a[href='/guides']") == 1
    end
  end

  test "a guide's parts each have their own heading and address", %{conn: conn} do
    for guide <- GuideHTML.guides() do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()
      ids = document |> LazyHTML.query("#guide-parts [data-part=guide-part]") |> LazyHTML.attribute("id")

      assert {guide.slug, ids != []} == {guide.slug, true}
      assert {guide.slug, Enum.uniq(ids)} == {guide.slug, ids}
      assert {guide.slug, count(document, "#guide-parts [data-part=guide-part] > h2")} == {guide.slug, length(ids)}
    end
  end

  test "each guide tells search engines its own title, description, address and place in the site", %{conn: conn} do
    guides = GuideHTML.guides()
    titles = [GuideHTML.index_title() | Enum.map(guides, & &1.title)]
    descriptions = [GuideHTML.index_description() | Enum.map(guides, & &1.description)]

    assert Enum.uniq(titles) == titles
    assert Enum.uniq(descriptions) == descriptions
    assert Enum.all?(descriptions, &(String.length(&1) <= 160))

    for guide <- guides do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()
      address = DirmoonWeb.Endpoint.url() <> "/guides/" <> guide.slug

      assert document |> LazyHTML.query("title") |> LazyHTML.text() =~ guide.title
      assert document |> LazyHTML.query("link[rel=canonical]") |> LazyHTML.attribute("href") == [address]
      assert document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content") == [guide.description]
      assert count(document, "meta[name=robots]") == 0

      assert %{"@graph" => [article, breadcrumb]} = structured_data(document)

      assert %{"@type" => "Article", "headline" => headline, "url" => ^address, "datePublished" => published} =
               article

      assert headline == guide.title
      assert {:ok, _date} = Date.from_iso8601(published)

      assert Enum.map(breadcrumb["itemListElement"], &{&1["position"], &1["item"]}) == [
               {1, DirmoonWeb.Endpoint.url() <> "/"},
               {2, DirmoonWeb.Endpoint.url() <> "/guides"},
               {3, address}
             ]
    end
  end

  test "the list of guides tells search engines its address and place in the site", %{conn: conn} do
    document = conn |> get(~p"/guides") |> html_response(200) |> LazyHTML.from_document()
    address = DirmoonWeb.Endpoint.url() <> "/guides"

    assert document |> LazyHTML.query("link[rel=canonical]") |> LazyHTML.attribute("href") == [address]

    assert document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content") ==
             [GuideHTML.index_description()]

    assert %{"@graph" => [%{"@type" => "CollectionPage", "url" => ^address}, breadcrumb]} = structured_data(document)
    assert Enum.map(breadcrumb["itemListElement"], & &1["item"]) == [DirmoonWeb.Endpoint.url() <> "/", address]
  end

  test "a guide ends with what to do next, at the configured price, and the other guides", %{conn: conn} do
    price = OfferDisplay.single_research(Billing.offer()).price

    for guide <- GuideHTML.guides() do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()
      others = for other <- GuideHTML.guides(), other != guide, do: "guide-link-#{other.slug}"

      assert count(document, "#guide-next-step #guide-start-link[href='/']") == 1
      assert document |> LazyHTML.query("#guide-next-step-price") |> LazyHTML.text() =~ price

      assert count(
               document,
               "#guide-next-step #guide-sample-report-link[href='#{SampleReportController.first_sample_path()}']"
             ) == 1

      assert document |> LazyHTML.query("#other-guides [data-part=guide-links] a") |> LazyHTML.attribute("id") == others
    end
  end

  test "every figure a guide quotes is set apart and links to a sample page that exists", %{conn: conn} do
    known = Enum.map(SampleReportHTML.page_names(), &SampleReportController.page_path/1)

    for guide <- GuideHTML.guides() do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()
      links = document |> LazyHTML.query("[data-part=real-example] a") |> LazyHTML.attribute("href")

      assert {guide.slug, links != []} == {guide.slug, true}
      assert {guide.slug, count(document, "[data-part=real-example]")} == {guide.slug, length(links)}
      assert {guide.slug, Enum.reject(links, &(&1 in known))} == {guide.slug, []}

      outside = document |> LazyHTML.query("#guide-parts [data-part=guide-part] > div > :not(aside)") |> LazyHTML.text()
      assert {guide.slug, Regex.scan(~r/\d{2,}/, outside)} == {guide.slug, []}
    end
  end

  test "a guide's own links lead to pages of the site that exist", %{conn: conn} do
    known =
      ["/", "/guides"] ++
        Enum.map(GuideHTML.guides(), &"/guides/#{&1.slug}") ++
        Enum.map(SampleReportHTML.page_names(), &SampleReportController.page_path/1)

    for guide <- GuideHTML.guides() do
      links =
        conn
        |> get(~p"/guides/#{guide.slug}")
        |> html_response(200)
        |> LazyHTML.from_document()
        |> LazyHTML.query("#guide a[href]")
        |> LazyHTML.attribute("href")

      assert {guide.slug, Enum.reject(links, &(&1 in known))} == {guide.slug, []}
    end
  end

  test "a signed-in visitor reads the guides too", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    assert conn |> get(~p"/guides") |> html_response(200) =~ "guide-link-"
    assert conn |> get(~p"/guides/#{hd(GuideHTML.guides()).slug}") |> html_response(200) =~ "guide-parts"
  end

  test "an address with no guide is not found", %{conn: conn} do
    assert conn |> get("/guides/not-a-guide") |> html_response(404)
    assert GuideHTML.guide("not-a-guide") == nil
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()

  defp classes(document, selector) do
    document |> LazyHTML.query(selector) |> LazyHTML.attribute("class") |> Enum.flat_map(&String.split/1)
  end

  defp structured_data(document) do
    document |> LazyHTML.query("script[type='application/ld+json']") |> LazyHTML.text() |> Jason.decode!()
  end
end
