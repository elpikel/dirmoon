defmodule Dirmoon.DataForSEO.HTTPTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Dirmoon.DataForSEO.HTTP

  @login "test-dataforseo-login"
  @password "test-dataforseo-password"

  test "phrase ideas return the phrases with volume, cpc in USD, monthly trend, the raw response and the cost" do
    stub_json(keywords_for_keywords_body())

    assert {:ok, %{rows: rows, raw: raw, cost: cost}} =
             HTTP.phrase_ideas(%{seeds: ["buty do biegania"], location_code: 2616, language_code: "pl"})

    assert [first, second] = rows
    assert first.phrase == "buty do biegania"
    assert first.search_volume == 27_100
    assert Decimal.equal?(first.cpc, Decimal.new("0.38"))
    assert first.currency == "USD"

    assert first.trend == [
             %{year: 2026, month: 10, search_volume: 22_200},
             %{year: 2026, month: 9, search_volume: 27_100}
           ]

    assert second == %{
             phrase: "buty do biegania damskie",
             search_volume: nil,
             cpc: nil,
             currency: "USD",
             trend: []
           }

    assert raw == keywords_for_keywords_body()
    assert Decimal.equal?(cost, Decimal.new("0.09"))
  end

  test "phrase ideas post one task with the seeds, location and language to the keywords for keywords endpoint" do
    stub_json(keywords_for_keywords_body())

    HTTP.phrase_ideas(%{seeds: ["buty do biegania", "buty trailowe"], location_code: 2616, language_code: "pl"})

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/keywords_data/google_ads/keywords_for_keywords/live"

    assert Jason.decode!(body) == [
             %{"keywords" => ["buty do biegania", "buty trailowe"], "location_code" => 2616, "language_code" => "pl"}
           ]
  end

  test "worldwide phrase ideas post the seeds and language with no location" do
    stub_json(keywords_for_keywords_body())

    HTTP.phrase_ideas(%{seeds: ["kayak rental"], language_code: "en"})

    assert_received {:request,
                     %{method: "POST", path: "/v3/keywords_data/google_ads/keywords_for_keywords/live", body: body}}

    assert Jason.decode!(body) == [%{"keywords" => ["kayak rental"], "language_code" => "en"}]
  end

  test "phrase ideas for more than twenty seeds fail without a request" do
    stub_json(keywords_for_keywords_body())
    seeds = Enum.map(1..21, &"fraza #{&1}")

    assert HTTP.phrase_ideas(%{seeds: seeds, location_code: 2616, language_code: "pl"}) ==
             {:error, :too_many_phrases}

    refute_received {:request, _request}
  end

  test "search volumes return volume, cpc and trend per phrase, the raw response and the cost" do
    stub_json(search_volume_body())

    assert {:ok, %{rows: rows, raw: raw, cost: cost}} =
             HTTP.search_volumes(%{phrases: ["kup laptop", "tani laptop"], location_code: 2616, language_code: "pl"})

    assert [kup, tani] = rows
    assert kup.phrase == "kup laptop"
    assert kup.search_volume == 2900
    assert Decimal.equal?(kup.cpc, Decimal.new("7.95"))
    assert kup.currency == "USD"

    assert kup.trend == [
             %{year: 2026, month: 10, search_volume: 2400},
             %{year: 2026, month: 9, search_volume: 2900}
           ]

    assert tani.phrase == "tani laptop"
    assert tani.search_volume == 1300
    assert raw == search_volume_body()
    assert Decimal.equal?(cost, Decimal.new("0.09"))
  end

  test "search volumes post one task with the phrases to the search volume endpoint" do
    stub_json(search_volume_body())

    HTTP.search_volumes(%{phrases: ["kup laptop", "tani laptop"], location_code: 1_011_615, language_code: "pl"})

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/keywords_data/google_ads/search_volume/live"

    assert Jason.decode!(body) == [
             %{"keywords" => ["kup laptop", "tani laptop"], "location_code" => 1_011_615, "language_code" => "pl"}
           ]
  end

  test "worldwide search volumes post the phrases and language with no location" do
    stub_json(search_volume_body())

    HTTP.search_volumes(%{phrases: ["kayak rental", "canoe rental"], language_code: "en"})

    assert_received {:request, %{method: "POST", path: "/v3/keywords_data/google_ads/search_volume/live", body: body}}
    assert Jason.decode!(body) == [%{"keywords" => ["kayak rental", "canoe rental"], "language_code" => "en"}]
  end

  test "search volumes for more than a thousand phrases fail without a request" do
    stub_json(search_volume_body())
    phrases = Enum.map(1..1001, &"fraza #{&1}")

    assert HTTP.search_volumes(%{phrases: phrases, location_code: 2616, language_code: "pl"}) ==
             {:error, :too_many_phrases}

    refute_received {:request, _request}
  end

  test "the serp top 10 returns only organic results with position, url, domain and title, the raw response and the cost" do
    stub_json(serp_body())

    assert {:ok, %{rows: rows, raw: raw, cost: cost}} =
             HTTP.serp_top10(%{phrase: "buty do biegania", location_code: 2616, language_code: "pl"})

    assert rows == [
             %{
               position: 1,
               url: "https://www.example.pl/buty-do-biegania",
               domain: "www.example.pl",
               title: "Buty do biegania – sklep"
             },
             %{
               position: 2,
               url: "https://dirmoon-test.example/buty",
               domain: "dirmoon-test.example",
               title: "Ranking butów"
             }
           ]

    assert raw == serp_body()
    assert Decimal.equal?(cost, Decimal.new("0.002"))
  end

  test "the serp top 10 posts one task with depth 10 to the organic live advanced endpoint" do
    stub_json(serp_body())

    HTTP.serp_top10(%{phrase: "buty do biegania", location_code: 2616, language_code: "pl"})

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/serp/google/organic/live/advanced"

    assert Jason.decode!(body) == [
             %{"keyword" => "buty do biegania", "location_code" => 2616, "language_code" => "pl", "depth" => 10}
           ]
  end

  test "the serp top 10 keeps at most ten organic results ordered by position" do
    items = Enum.map(12..1//-1, &organic_item/1)
    stub_json(serp_body_with_items(items))

    assert {:ok, %{rows: rows}} = HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"})

    assert Enum.map(rows, & &1.position) == Enum.to_list(1..10)
  end

  test "a result behind a Google redirect link gets its site from the breadcrumb, then from the website name" do
    redirect = "https://google.com/goto?url=CAESZQHEIkXX&gsessionid=4Sety"

    stub_json(
      serp_body_with_items([
        Map.merge(organic_item(1), %{
          "url" => redirect,
          "domain" => "google.com",
          "breadcrumb" => "https://www.lodowisko-testowe.example › place › gdansk",
          "website_name" => "Lodowisko Testowe"
        }),
        Map.merge(organic_item(2), %{
          "url" => redirect,
          "domain" => "google.com",
          "breadcrumb" => "http://sam-adres.example",
          "website_name" => nil
        }),
        Map.merge(organic_item(3), %{
          "url" => redirect,
          "domain" => "google.com",
          "breadcrumb" => "Strona główna › Łyżwy",
          "website_name" => "tylko-nazwa.example"
        }),
        Map.merge(organic_item(4), %{
          "url" => redirect,
          "domain" => "google.com",
          "breadcrumb" => nil,
          "website_name" => nil
        }),
        Map.merge(organic_item(5), %{"url" => "https://support.google.com/maps", "domain" => "support.google.com"})
      ])
    )

    assert {:ok, %{rows: rows}} = HTTP.serp_top10(%{phrase: "gdzie na łyżwy", location_code: 2616, language_code: "pl"})

    assert Enum.map(rows, &{&1.position, &1.domain, &1.url}) == [
             {1, "lodowisko-testowe.example", "https://www.lodowisko-testowe.example"},
             {2, "sam-adres.example", "http://sam-adres.example"},
             {3, "tylko-nazwa.example", redirect},
             {4, "google.com", redirect},
             {5, "support.google.com", "https://support.google.com/maps"}
           ]
  end

  test "the rows of a stored serp response are parsed like a fresh one" do
    assert [%{position: 1, domain: "www.example.pl"}, %{position: 2}] = HTTP.serp_rows_from_raw(serp_body())
    assert HTTP.serp_rows_from_raw(%{"tasks" => [%{"result" => nil}]}) == []
    assert HTTP.serp_rows_from_raw(%{"demo" => true}) == []
  end

  test "the serp top 10 with no search results returns no rows" do
    stub_json(failed_task_body(%{status_code: 40_102, status_message: "No Search Results."}))

    assert {:ok, %{rows: [], cost: cost}} =
             HTTP.serp_top10(%{phrase: "fraza bez wyników", location_code: 2616, language_code: "pl"})

    assert Decimal.equal?(cost, 0)
  end

  test "ranked phrases return each organic phrase the domain ranks for with its position, address and volume" do
    stub_json(ranked_body())

    assert {:ok, %{rows: rows, raw: raw, cost: cost}} = HTTP.ranked_phrases(ranked_request())

    assert rows == [
             %{
               phrase: "hotel dla psów gdańsk",
               position: 3,
               url: "https://hotel-dla-psow-testowy.example/gdansk",
               search_volume: 320
             },
             %{
               phrase: "opieka nad psem",
               position: 14,
               url: "https://hotel-dla-psow-testowy.example/opieka",
               search_volume: nil
             }
           ]

    assert raw == ranked_body()
    assert Decimal.equal?(cost, Decimal.new("0.0144"))
  end

  test "ranked phrases post one organic-only task for the domain to the labs ranked keywords endpoint" do
    stub_json(ranked_body())

    HTTP.ranked_phrases(ranked_request())

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/dataforseo_labs/google/ranked_keywords/live"

    assert Jason.decode!(body) == [
             %{
               "target" => "hotel-dla-psow-testowy.example",
               "location_code" => 2616,
               "language_code" => "pl",
               "item_types" => ["organic"],
               "limit" => 100
             }
           ]
  end

  test "ranked phrases leave out items that are not organic or lack the phrase, position or address" do
    complete = ranked_item(%{phrase: "hotel dla psów", position: 2, path: "/", search_volume: 90})

    incomplete = [
      put_in(complete, ["ranked_serp_element", "serp_item", "type"], "paid"),
      update_in(complete, ["ranked_serp_element", "serp_item"], &Map.delete(&1, "type")),
      update_in(complete, ["ranked_serp_element", "serp_item"], &Map.delete(&1, "rank_group")),
      put_in(complete, ["ranked_serp_element", "serp_item", "url"], nil),
      Map.delete(complete, "ranked_serp_element"),
      put_in(complete, ["keyword_data", "keyword"], nil),
      Map.delete(complete, "keyword_data"),
      "not an item"
    ]

    stub_json(ranked_body_with_items([complete | incomplete]))

    assert {:ok, %{rows: [%{phrase: "hotel dla psów", position: 2, search_volume: 90}]}} =
             HTTP.ranked_phrases(ranked_request())
  end

  test "a ranked phrase without its volume info has no volume" do
    item = ranked_item(%{phrase: "hotel dla psów", position: 2, path: "/", search_volume: 90})

    stub_json(
      ranked_body_with_items([
        update_in(item, ["keyword_data"], &Map.delete(&1, "keyword_info")),
        put_in(item, ["keyword_data", "keyword_info"], nil)
      ])
    )

    assert {:ok, %{rows: [%{search_volume: nil}, %{search_volume: nil}]}} = HTTP.ranked_phrases(ranked_request())
  end

  test "a domain DataForSEO knows no ranked phrases for returns no rows" do
    stub_json(ranked_body_with_items(nil))
    assert {:ok, %{rows: []}} = HTTP.ranked_phrases(ranked_request())

    stub_json(Map.update!(ranked_body(), "tasks", fn [task] -> [Map.put(task, "result", nil)] end))
    assert {:ok, %{rows: []}} = HTTP.ranked_phrases(ranked_request())

    stub_json(failed_task_body(%{status_code: 40_102, status_message: "No Search Results."}))
    assert {:ok, %{rows: []}} = HTTP.ranked_phrases(ranked_request())
  end

  test "a failed ranked phrases task, whatever its status, is ranked phrases unavailable with its message, raw response and cost" do
    for {status_code, status_message} <- [
          {40_501, "Invalid Field: 'location_code'."},
          {40_501, "Invalid Field: 'target'."},
          {40_999, "Something DataForSEO never documented."}
        ] do
      body = %{failed_task_body(%{status_code: status_code, status_message: status_message}) | "cost" => 0.012}
      stub_json(body)

      assert {:error, {:ranked_phrases_unavailable, %{message: message, raw: ^body, cost: cost}}} =
               HTTP.ranked_phrases(ranked_request())

      assert message == "DataForSEO: " <> status_message
      assert Decimal.equal?(cost, Decimal.new("0.012"))
    end
  end

  test "a failed ranked phrases task without a message or a cost is unavailable with its status code at no cost" do
    body = update_in(failed_task_body(%{status_code: 40_501, status_message: nil}), ["tasks"], &task_without_message/1)
    stub_json(Map.delete(body, "cost"))

    assert {:error, {:ranked_phrases_unavailable, %{message: "DataForSEO: status 40501", cost: cost}}} =
             HTTP.ranked_phrases(ranked_request())

    assert Decimal.equal?(cost, 0)
  end

  test "a ranked phrases task refused for the account's status or rate is an error to retry, not unavailable" do
    for {status_code, status_message} <- [
          {40_103, "Unverified status."},
          {40_202, "Rate limit per minute exceeded."}
        ] do
      stub_json(failed_task_body(%{status_code: status_code, status_message: status_message}))

      assert HTTP.ranked_phrases(ranked_request()) == {:error, "DataForSEO: " <> status_message}
    end
  end

  test "a ranked phrases or business profile task refused for want of a subscription to that API is unavailable" do
    body = failed_task_body(%{status_code: 40_204, status_message: "Access denied. Activate your subscription."})
    stub_json(body)

    assert {:error, {:ranked_phrases_unavailable, %{message: "DataForSEO: Access denied. Activate your subscription."}}} =
             HTTP.ranked_phrases(ranked_request())

    assert {:error, {:business_profile_unavailable, %{raw: ^body}}} = HTTP.business_profile(business_request())
  end

  test "a ranked phrases or business profile task DataForSEO failed internally is an error to retry" do
    for {status_code, status_message} <- [{50_000, "Internal Error."}, {40_101, "Internal SE Server Error."}] do
      stub_json(failed_task_body(%{status_code: status_code, status_message: status_message}))

      assert HTTP.ranked_phrases(ranked_request()) == {:error, "DataForSEO: " <> status_message}
      assert HTTP.business_profile(business_request()) == {:error, "DataForSEO: " <> status_message}
    end
  end

  test "ranked phrases that fail before DataForSEO answers for the task are an error to retry" do
    stub_json(%{"status_code" => 40_202, "status_message" => "Rate limit per minute exceeded."}, 429)

    assert HTTP.ranked_phrases(ranked_request()) == {:error, "DataForSEO: Rate limit per minute exceeded."}

    stub_json(%{}, 500)
    assert HTTP.ranked_phrases(ranked_request()) == {:error, "DataForSEO: HTTP 500"}
  end

  test "a serp top 10 task whose search DataForSEO failed to fetch is a service error, told apart from other failures" do
    for {status_code, status_message} <- [
          {40_101, "Internal SE Server Error."},
          {50_000, "Internal Error."},
          {59_999, "Internal Error."}
        ] do
      stub_json(failed_task_body(%{status_code: status_code, status_message: status_message}))

      assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 1_011_475, language_code: "pl"}) ==
               {:error, {:service_error, %{status_code: status_code, message: "DataForSEO: " <> status_message}}}
    end
  end

  test "a whole serp top 10 request DataForSEO failed internally is a service error too" do
    stub_json(%{"status_code" => 50_000, "status_message" => "Internal Error.", "cost" => 0, "tasks" => nil})

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
             {:error, {:service_error, %{status_code: 50_000, message: "DataForSEO: Internal Error."}}}

    assert HTTP.phrase_ideas(%{seeds: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: Internal Error."}
  end

  test "a serp top 10 task refused for the account's status, subscription or rate, or with a code not placed, stays a plain error" do
    for {status_code, status_message} <- [
          {40_103, "Unverified status."},
          {40_204, "Access denied. Activate your subscription."},
          {40_202, "Rate limit per minute exceeded."}
        ] do
      stub_json(failed_task_body(%{status_code: status_code, status_message: status_message}))

      assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
               {:error, "DataForSEO: " <> status_message}
    end
  end

  test "a serp top 10 that fails before DataForSEO answers stays a plain error" do
    Req.Test.stub(HTTP, &Req.Test.transport_error(&1, :timeout))

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: timeout"}
  end

  test "an unsupported location for another endpoint keeps DataForSEO's message" do
    stub_json(failed_task_body(%{status_code: 40_501, status_message: "Invalid Field: 'location_code'."}))

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 1, language_code: "pl"}) ==
             {:error, "DataForSEO: Invalid Field: 'location_code'."}
  end

  test "the indexed page count is Google's result count for the domain's site search, with the raw response and cost" do
    stub_json(site_search_body(%{"se_results_count" => 1_240}))

    assert {:ok, %{count: 1_240, raw: raw, cost: cost}} = HTTP.indexed_page_count(indexed_request())

    assert raw == site_search_body(%{"se_results_count" => 1_240})
    assert Decimal.equal?(cost, Decimal.new("0.01"))
  end

  test "the indexed page count posts one site search with depth 10 to the organic live advanced endpoint" do
    stub_json(site_search_body(%{"se_results_count" => 7}))

    HTTP.indexed_page_count(indexed_request())

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/serp/google/organic/live/advanced"

    assert Jason.decode!(body) == [
             %{
               "keyword" => "site:hotel-dla-psow-testowy.example",
               "location_code" => 1_011_700,
               "language_code" => "pl",
               "depth" => 10
             }
           ]
  end

  test "a site search with no results, or a missing or odd count, counts zero pages" do
    for result <- [%{"se_results_count" => 0}, %{"se_results_count" => nil}, %{}, %{"se_results_count" => "12"}] do
      stub_json(site_search_body(result))

      assert {:ok, %{count: 0}} = HTTP.indexed_page_count(indexed_request())
    end

    stub_json(Map.update!(site_search_body(%{}), "tasks", fn [task] -> [Map.put(task, "result", nil)] end))
    assert {:ok, %{count: 0}} = HTTP.indexed_page_count(indexed_request())

    stub_json(failed_task_body(%{status_code: 40_102, status_message: "No Search Results."}))
    assert {:ok, %{count: 0}} = HTTP.indexed_page_count(indexed_request())
  end

  test "a failed site search returns DataForSEO's message" do
    stub_json(failed_task_body(%{status_code: 40_501, status_message: "Invalid Field: 'location_code'."}))

    assert HTTP.indexed_page_count(indexed_request()) == {:error, "DataForSEO: Invalid Field: 'location_code'."}
  end

  test "a business profile returns the profile Google shows for the name, with the raw response and cost" do
    body = business_info_body([business_item()])
    stub_json(body)

    assert {:ok, %{profile: profile, raw: ^body, cost: cost}} = HTTP.business_profile(business_request())

    assert profile == %{
             title: "Hotel dla psów Testowy",
             address: "ul. Testowa 1, 80-001 Gdańsk",
             phone: "+48 500 000 000",
             url: "https://www.hotel-dla-psow-testowy.example/",
             domain: "www.hotel-dla-psow-testowy.example",
             rating: 4.6,
             votes: 38,
             claimed: true
           }

    assert Decimal.equal?(cost, Decimal.new("0.0054"))
  end

  test "a business profile posts one task with the name, location and language to the my business info endpoint" do
    stub_json(business_info_body([business_item()]))

    HTTP.business_profile(%{business_request() | name: "Hotel 100% dla psów"})

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/business_data/google/my_business_info/live"

    assert Jason.decode!(body) == [
             %{"keyword" => "Hotel 100%25 dla psów", "location_code" => 1_011_700, "language_code" => "pl"}
           ]
  end

  test "a business Google has no profile for, however DataForSEO says so, has no profile" do
    for body <- [
          business_info_body(nil),
          business_info_body([]),
          Map.update!(business_info_body([]), "tasks", fn [task] -> [Map.put(task, "result", nil)] end),
          failed_task_body(%{status_code: 40_102, status_message: "No Search Results."})
        ] do
      stub_json(body)

      assert {:ok, %{profile: nil}} = HTTP.business_profile(business_request())
    end
  end

  test "a profile's missing or odd fields are left empty" do
    item = %{"type" => "google_business_info", "title" => 7, "rating" => "4.5", "is_claimed" => "yes"}
    stub_json(business_info_body([item]))

    assert {:ok, %{profile: profile}} = HTTP.business_profile(business_request())

    assert profile == %{
             title: nil,
             address: nil,
             phone: nil,
             url: nil,
             domain: nil,
             rating: nil,
             votes: nil,
             claimed: nil
           }

    stub_json(business_info_body([Map.put(item, "rating", %{"value" => "4.5", "votes_count" => 2.5})]))
    assert {:ok, %{profile: %{rating: nil, votes: nil}}} = HTTP.business_profile(business_request())
  end

  test "a failed business profile task is business profile unavailable with its message, raw response and cost" do
    body = %{
      failed_task_body(%{status_code: 40_501, status_message: "Invalid Field: 'location_code'."})
      | "cost" => 0.0054
    }

    stub_json(body)

    assert {:error, {:business_profile_unavailable, %{message: message, raw: ^body, cost: cost}}} =
             HTTP.business_profile(business_request())

    assert message == "DataForSEO: Invalid Field: 'location_code'."
    assert Decimal.equal?(cost, Decimal.new("0.0054"))
  end

  test "a business profile task refused for the account's rate is an error to retry, not unavailable" do
    stub_json(failed_task_body(%{status_code: 40_202, status_message: "Rate limit per minute exceeded."}))

    assert HTTP.business_profile(business_request()) == {:error, "DataForSEO: Rate limit per minute exceeded."}
  end

  test "linking sites are the distinct sites linking to each domain, matched by target whatever the order" do
    body =
      linking_sites_body([
        linking_sites_item("drugi-hotel.example", 4),
        linking_sites_item("www.hotel-dla-psow-testowy.example", 17)
      ])

    stub_json(body)

    assert {:ok, %{rows: rows, raw: ^body, cost: cost}} =
             HTTP.linking_sites(%{domains: ["hotel-dla-psow-testowy.example", "drugi-hotel.example"]})

    assert rows == [
             %{domain: "hotel-dla-psow-testowy.example", linking_sites: 17},
             %{domain: "drugi-hotel.example", linking_sites: 4}
           ]

    assert Decimal.equal?(cost, Decimal.new("0.024072"))
  end

  test "linking sites post one task with every domain once, bare and without www., to the bulk referring domains endpoint" do
    stub_json(linking_sites_body([]))

    HTTP.linking_sites(%{domains: ["WWW.Hotel-Testowy.example", "hotel-testowy.example", " drugi-hotel.example "]})

    assert_received {:request, %{method: "POST", path: path, body: body}}
    assert path == "/v3/backlinks/bulk_referring_domains/live"
    assert Jason.decode!(body) == [%{"targets" => ["hotel-testowy.example", "drugi-hotel.example"]}]
  end

  test "an international domain is sent and answered in its ASCII form, whichever form it was given in" do
    stub_json(linking_sites_body([linking_sites_item("www.żółw.pl", 7)]))

    assert {:ok, %{rows: [%{domain: "xn--w-uga1v8h.pl", linking_sites: 7}]}} =
             HTTP.linking_sites(%{domains: ["Żółw.pl", "xn--w-uga1v8h.pl"]})

    assert_received {:request, %{body: body}}
    assert Jason.decode!(body) == [%{"targets" => ["xn--w-uga1v8h.pl"]}]
  end

  test "a domain the answer says nothing about, or gives no whole count for, has no row instead of zero" do
    stub_json(
      linking_sites_body([
        linking_sites_item("pierwszy.example", nil),
        linking_sites_item("drugi.example", "12"),
        linking_sites_item("trzeci.example", -1),
        %{"referring_main_domains" => 5},
        linking_sites_item("obcy.example", 9)
      ])
    )

    assert {:ok, %{rows: []}} =
             HTTP.linking_sites(%{domains: ["pierwszy.example", "drugi.example", "trzeci.example", "czwarty.example"]})

    for body <- [
          Map.update!(linking_sites_body([]), "tasks", fn [task] -> [Map.put(task, "result", nil)] end),
          Map.update!(linking_sites_body([]), "tasks", fn [task] -> [Map.put(task, "result", [%{"items" => nil}])] end),
          failed_task_body(%{status_code: 40_102, status_message: "No Search Results."})
        ] do
      stub_json(body)

      assert {:ok, %{rows: []}} = HTTP.linking_sites(%{domains: ["pierwszy.example"]})
    end
  end

  test "no domain asks nothing and costs nothing; too many domains are refused before asking" do
    Req.Test.stub(HTTP, fn _conn -> raise "no request expected" end)

    assert {:ok, %{rows: [], raw: %{}, cost: cost}} = HTTP.linking_sites(%{domains: []})
    assert Decimal.equal?(cost, 0)

    domains = Enum.map(1..21, &"hotel-#{&1}.example")
    assert HTTP.linking_sites(%{domains: domains}) == {:error, :too_many_domains}
  end

  test "linking sites refused for want of access, for the task or the whole request, are unavailable with the cost" do
    task_refusal = %{
      failed_task_body(%{status_code: 40_204, status_message: "Access denied. Visit Plans and Subscriptions."})
      | "cost" => 0.024
    }

    request_refusal = %{"status_code" => 40_204, "status_message" => "Access denied.", "cost" => 0, "tasks" => nil}

    stub_json(task_refusal)

    assert {:error, {:linking_sites_unavailable, %{message: message, raw: ^task_refusal, cost: cost}}} =
             HTTP.linking_sites(%{domains: ["hotel-testowy.example"]})

    assert message == "DataForSEO: Access denied. Visit Plans and Subscriptions."
    assert Decimal.equal?(cost, Decimal.new("0.024"))

    stub_json(request_refusal)

    assert {:error, {:linking_sites_unavailable, %{message: "DataForSEO: Access denied.", raw: ^request_refusal}}} =
             HTTP.linking_sites(%{domains: ["hotel-testowy.example"]})
  end

  test "linking sites refused for the account's rate, or failed inside DataForSEO, are an error to retry" do
    for {status_code, status_message} <- [{40_202, "Rate limit per minute exceeded."}, {50_000, "Internal Error."}] do
      stub_json(failed_task_body(%{status_code: status_code, status_message: status_message}))

      assert HTTP.linking_sites(%{domains: ["hotel-testowy.example"]}) == {:error, "DataForSEO: " <> status_message}
    end
  end

  test "a whole request refused for want of access is still an error with its message for the other endpoints" do
    stub_json(%{"status_code" => 40_204, "status_message" => "Access denied.", "cost" => 0, "tasks" => nil})

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: Access denied."}
  end

  test "a city is resolved to its location code from the country's city locations" do
    stub_json(locations_body())

    assert {:ok, %{location_code: 1_011_615, name: "Warsaw,Masovian Voivodeship,Poland", raw: raw, cost: cost}} =
             HTTP.find_location(%{city: "warsaw", country_code: "PL"})

    assert raw == locations_body()
    assert Decimal.equal?(cost, 0)
    assert_received {:request, %{method: "GET", path: "/v3/keywords_data/google_ads/locations/pl"}}
  end

  test "the countries are the Google Ads locations of type Country, with their ISO code, location code and name" do
    stub_json(all_locations_body())

    assert HTTP.countries() ==
             {:ok,
              [
                %{country_code: "US", location_code: 2840, name: "United States"},
                %{country_code: "BR", location_code: 2076, name: "Brazil"}
              ]}

    assert_received {:request, %{method: "GET", path: "/v3/keywords_data/google_ads/locations"}}
  end

  test "the languages are the keyword endpoints' languages with their code and name" do
    stub_json(languages_body())

    assert HTTP.languages() ==
             {:ok, [%{language_code: "ar", name: "Arabic"}, %{language_code: "pt", name: "Portuguese"}]}

    assert_received {:request, %{method: "GET", path: "/v3/keywords_data/google_ads/languages"}}
  end

  test "a failed countries or languages request returns DataForSEO's message" do
    stub_json(%{"status_code" => 40_000, "status_message" => "You can set only one task at a time."}, 400)

    assert HTTP.countries() == {:error, "DataForSEO: You can set only one task at a time."}
    assert HTTP.languages() == {:error, "DataForSEO: You can set only one task at a time."}
  end

  @tag :capture_log
  test "a refusal of dirmoon's account, for the task or the whole request, whatever the HTTP status, is an account refusal" do
    for {status_code, message} <- [
          {40_100, "You are not authorized to access this resource."},
          {40_200, "Payment Required."},
          {40_210, "Insufficient Funds."}
        ] do
      refusal = {:error, {:account_refused, %{service: "DataForSEO", status_code: status_code, message: message}}}

      stub_json(%{"status_code" => status_code, "status_message" => message, "cost" => 0, "tasks" => nil}, 402)
      assert HTTP.phrase_ideas(%{seeds: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) == refusal
      assert HTTP.countries() == refusal

      stub_json(failed_task_body(%{status_code: status_code, status_message: message}))
      assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) == refusal
      assert HTTP.search_volumes(%{phrases: ["hotel"], location_code: 2616, language_code: "pl"}) == refusal
      assert HTTP.business_profile(business_request()) == refusal
      assert HTTP.linking_sites(%{domains: ["hotel-testowy.example"]}) == refusal
      assert HTTP.ranked_phrases(ranked_request()) == refusal
    end
  end

  test "an account refusal is logged for the owner with what to do" do
    stub_json(%{"status_code" => 40_200, "status_message" => "Payment Required.", "cost" => 0, "tasks" => nil}, 402)

    log = capture_log(fn -> HTTP.phrase_ideas(%{seeds: ["kawa"], location_code: 2616, language_code: "pl"}) end)

    assert log =~ "[error]"
    assert log =~ "DataForSEO refused the request: Payment Required. (40200). Top up or check the DataForSEO account"
  end

  @tag :capture_log
  test "a failed task inside an answer whose HTTP status isn't 200 reports the task's own code and message, never \"Ok.\"" do
    stub_json(failed_task_body(%{status_code: 40_200, status_message: "Payment Required."}), 402)

    assert HTTP.serp_top10(%{phrase: "kawa", location_code: 2616, language_code: "pl"}) ==
             {:error, {:account_refused, %{service: "DataForSEO", status_code: 40_200, message: "Payment Required."}}}

    stub_json(failed_task_body(%{status_code: 40_501, status_message: "Invalid Field: 'location_code'."}), 400)

    assert HTTP.serp_top10(%{phrase: "kawa", location_code: 1, language_code: "pl"}) ==
             {:error, "DataForSEO: Invalid Field: 'location_code'."}
  end

  test "an answer whose top level says Ok. without any task, under an HTTP error, is that HTTP status" do
    stub_json(%{"status_code" => 20_000, "status_message" => "Ok.", "tasks" => []}, 402)

    assert HTTP.phrase_ideas(%{seeds: ["kawa"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: HTTP 402"}
  end

  test "a city outside Poland matches whatever accents it is typed with" do
    stub_json(brazil_locations_body())

    assert {:ok, %{location_code: 1_001_773}} = HTTP.find_location(%{city: "São Paulo", country_code: "BR"})
    assert {:ok, %{location_code: 1_001_773}} = HTTP.find_location(%{city: "sao paulo", country_code: "br"})
    assert_received {:request, %{method: "GET", path: "/v3/keywords_data/google_ads/locations/br"}}
  end

  test "a city name without Polish diacritics matches the city with them" do
    stub_json(locations_body())

    assert {:ok, %{location_code: 1_011_700}} = HTTP.find_location(%{city: "Gdansk", country_code: "PL"})
    assert {:ok, %{location_code: 1_011_800}} = HTTP.find_location(%{city: " Łódź ", country_code: "PL"})
  end

  test "the cities with a name are every city location of the country whose name starts with what was typed" do
    stub_json(portlands_body())

    assert HTTP.cities_named(%{city: "portland", country_code: "US"}) ==
             {:ok,
              [
                %{location_code: 1_018_687, name: "Portland,Maine,United States"},
                %{location_code: 1_024_543, name: "Portland,Oregon,United States"}
              ]}

    assert_received {:request, %{method: "GET", path: "/v3/keywords_data/google_ads/locations/us"}}

    assert HTTP.cities_named(%{city: " Portland ,  oregon", country_code: "US"}) ==
             {:ok, [%{location_code: 1_024_543, name: "Portland,Oregon,United States"}]}

    assert HTTP.cities_named(%{city: "Oregon", country_code: "US"}) == {:ok, []}
    assert HTTP.cities_named(%{city: "Portland, Texas", country_code: "US"}) == {:ok, []}
    assert HTTP.cities_named(%{city: " , ", country_code: "US"}) == {:ok, []}
  end

  test "a city typed with its region resolves to that one" do
    stub_json(portlands_body())

    assert {:ok, %{location_code: 1_024_543}} = HTTP.find_location(%{city: "Portland, Oregon", country_code: "US"})
  end

  test "the cities with a name can't be asked for without a two-letter country code, and a failed request is its message" do
    assert HTTP.cities_named(%{city: "Portland", country_code: "USA"}) == {:error, :invalid_country_code}

    stub_json(%{"status_code" => 40_000, "status_message" => "You can set only one task at a time."}, 400)

    assert HTTP.cities_named(%{city: "Portland", country_code: "US"}) ==
             {:error, "DataForSEO: You can set only one task at a time."}
  end

  test "a city the country has no city location for is not found" do
    stub_json(locations_body())

    assert HTTP.find_location(%{city: "Mazowieckie", country_code: "PL"}) == {:error, :not_found}
    assert HTTP.find_location(%{city: "Masovian Voivodeship", country_code: "PL"}) == {:error, :not_found}
  end

  test "an error status from DataForSEO returns its message" do
    stub_json(
      %{"status_code" => 40_202, "status_message" => "Rate limit per minute exceeded.", "cost" => 0, "tasks" => nil},
      429
    )

    assert HTTP.phrase_ideas(%{seeds: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: Rate limit per minute exceeded."}
  end

  test "an error status at the top level of a 200 response returns its message" do
    stub_json(%{"status_code" => 40_000, "status_message" => "You can set only one task at a time.", "tasks" => []})

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: You can set only one task at a time."}
  end

  test "a failed task inside a 200 response returns the task's message" do
    stub_json(failed_task_body(%{status_code: 40_501, status_message: "Invalid Field: 'location_code'."}))

    assert HTTP.search_volumes(%{phrases: ["hotel dla psów"], location_code: 1, language_code: "pl"}) ==
             {:error, "DataForSEO: Invalid Field: 'location_code'."}
  end

  test "a search volumes or phrase ideas task refused for one text names that text apart from other failures" do
    message = "Invalid Field: 'keywords'. Keyword text has invalid characters or symbols: 'starbucks reserve ™'."
    stub_json(failed_task_body(%{status_code: 40_501, status_message: message}))

    refusal =
      {:error,
       {:refused_phrase, %{status_code: 40_501, message: "DataForSEO: " <> message, phrase: "starbucks reserve ™"}}}

    assert HTTP.search_volumes(%{phrases: ["kawa", "starbucks reserve ™"], location_code: 2616, language_code: "pl"}) ==
             refusal

    assert HTTP.phrase_ideas(%{seeds: ["kawa", "starbucks reserve ™"], location_code: 2616, language_code: "pl"}) ==
             refusal
  end

  test "a whole request refused for one text names that text too" do
    message = "Invalid Field: 'keywords'. Keyword text has invalid characters or symbols: 'kawa (palona)'."
    stub_json(%{"status_code" => 40_501, "status_message" => message, "cost" => 0, "tasks" => nil}, 400)

    assert HTTP.search_volumes(%{phrases: ["kawa (palona)"], location_code: 2616, language_code: "pl"}) ==
             {:error,
              {:refused_phrase, %{status_code: 40_501, message: "DataForSEO: " <> message, phrase: "kawa (palona)"}}}
  end

  test "a whole serp top 10 request refused for its text stays a plain error" do
    message = "Invalid Field: 'keyword'. Keyword text has invalid characters or symbols: 'kawa ™'."
    stub_json(%{"status_code" => 40_501, "status_message" => message, "cost" => 0, "tasks" => nil})

    assert HTTP.serp_top10(%{phrase: "kawa ™", location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: " <> message}
  end

  test "a failed task without a status message returns its status code" do
    stub_json(
      update_in(failed_task_body(%{status_code: 40_503, status_message: nil}), ["tasks"], &task_without_message/1)
    )

    assert HTTP.phrase_ideas(%{seeds: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: status 40503"}
  end

  test "a country code that is not two ASCII letters is rejected without a request" do
    stub_json(locations_body())

    assert HTTP.find_location(%{city: "Gdańsk", country_code: "../pl"}) == {:error, :invalid_country_code}
    assert HTTP.find_location(%{city: "Gdańsk", country_code: "PLN"}) == {:error, :invalid_country_code}
    assert HTTP.find_location(%{city: "Gdańsk", country_code: "Ł1"}) == {:error, :invalid_country_code}
    refute_received {:request, _request}
  end

  test "a transport failure returns an error" do
    Req.Test.stub(HTTP, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, "DataForSEO: " <> _reason} =
             HTTP.find_location(%{city: "Gdańsk", country_code: "PL"})
  end

  test "a successful top-level status without any task is an error" do
    stub_json(%{"status_code" => 20_000, "status_message" => "Ok.", "cost" => 0, "tasks" => []})

    assert HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: response without a task"}
  end

  test "an answer that is not JSON returns its HTTP status" do
    Req.Test.stub(HTTP, &Plug.Conn.send_resp(&1, 502, "Bad Gateway"))

    assert HTTP.phrase_ideas(%{seeds: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: HTTP 502"}
  end

  test "a transport failure carries the transport reason" do
    Req.Test.stub(HTTP, &Req.Test.transport_error(&1, :timeout))

    assert HTTP.search_volumes(%{phrases: ["hotel dla psów"], location_code: 2616, language_code: "pl"}) ==
             {:error, "DataForSEO: timeout"}
  end

  test "an answer without a cost costs nothing" do
    stub_json(Map.delete(search_volume_body(), "cost"))

    assert {:ok, %{cost: cost}} =
             HTTP.search_volumes(%{phrases: ["kup laptop"], location_code: 2616, language_code: "pl"})

    assert Decimal.equal?(cost, Decimal.new(0))
  end

  test "a cost given as a whole number or a numeric string is read as a decimal" do
    stub_json(Map.put(search_volume_body(), "cost", 1))

    assert {:ok, %{cost: integer_cost}} =
             HTTP.search_volumes(%{phrases: ["kup laptop"], location_code: 2616, language_code: "pl"})

    stub_json(Map.put(search_volume_body(), "cost", "0.0075"))

    assert {:ok, %{cost: string_cost}} =
             HTTP.search_volumes(%{phrases: ["kup laptop"], location_code: 2616, language_code: "pl"})

    assert Decimal.equal?(integer_cost, Decimal.new(1))
    assert Decimal.equal?(string_cost, Decimal.new("0.0075"))
  end

  test "a serp answer without an items list returns no rows" do
    stub_json(Map.update!(serp_body(), "tasks", fn [task] -> [Map.put(task, "result", [%{"items" => nil}])] end))

    assert {:ok, %{rows: []}} = HTTP.serp_top10(%{phrase: "hotel dla psów", location_code: 2616, language_code: "pl"})
  end

  test "requests use HTTP Basic auth with the configured credentials" do
    stub_json(search_volume_body())

    HTTP.search_volumes(%{phrases: ["kup laptop"], location_code: 2616, language_code: "pl"})

    assert_received {:request, %{authorization: authorization}}
    assert authorization == "Basic " <> Base.encode64("#{@login}:#{@password}")
  end

  test "the credentials never appear in a returned response, an error or a log" do
    stub_json(keywords_for_keywords_body())

    success_log =
      capture_log(fn ->
        assert {:ok, %{raw: raw}} =
                 HTTP.phrase_ideas(%{seeds: ["buty do biegania"], location_code: 2616, language_code: "pl"})

        refute inspect(raw) =~ @password
        refute inspect(raw) =~ @login
      end)

    stub_json(%{"status_code" => 40_100, "status_message" => "You are not authorized to access this resource."}, 401)

    error_log =
      capture_log(fn ->
        assert {:error, reason} = HTTP.serp_top10(%{phrase: "hotel", location_code: 2616, language_code: "pl"})
        refute inspect(reason) =~ @password
        refute inspect(reason) =~ @login
      end)

    refute success_log =~ @password
    refute error_log =~ @password
  end

  defp all_locations_body do
    envelope(%{
      cost: 0,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0,
        "path" => ["v3", "keywords_data", "google_ads", "locations"],
        "result" => [
          location(%{code: 2840, name: "United States", parent: nil, country_code: "US", type: "Country"}),
          location(%{code: 21_132, name: "Alaska,United States", parent: 2840, country_code: "US", type: "State"}),
          location(%{code: 2076, name: "Brazil", parent: nil, country_code: "BR", type: "Country"}),
          location(%{
            code: 1_001_773,
            name: "Sao Paulo,State of Sao Paulo,Brazil",
            parent: 20_106,
            country_code: "BR",
            type: "City"
          }),
          location(%{code: 9_999_999, name: "Nowhere", parent: nil, country_code: nil, type: "Country"})
        ]
      }
    })
  end

  defp portlands_body do
    envelope(%{
      cost: 0,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0,
        "path" => ["v3", "keywords_data", "google_ads", "locations", "us"],
        "result" => [
          location(%{code: 2840, name: "United States", parent: nil, country_code: "US", type: "Country"}),
          location(%{code: 21_170, name: "Oregon,United States", parent: 2840, country_code: "US", type: "State"}),
          location(%{
            code: 1_018_687,
            name: "Portland,Maine,United States",
            parent: 21_153,
            country_code: "US",
            type: "City"
          }),
          location(%{
            code: 1_024_543,
            name: "Portland,Oregon,United States",
            parent: 21_170,
            country_code: "US",
            type: "City"
          }),
          location(%{
            code: 9_058_761,
            name: "Portland,Oregon,United States",
            parent: 21_170,
            country_code: "US",
            type: "Airport"
          }),
          location(%{code: nil, name: "Portland,Nowhere,United States", parent: nil, country_code: "US", type: "City"}),
          location(%{code: 1_024_544, name: nil, parent: 21_170, country_code: "US", type: "City"}),
          "not a location"
        ]
      }
    })
  end

  defp brazil_locations_body do
    envelope(%{
      cost: 0,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0,
        "path" => ["v3", "keywords_data", "google_ads", "locations", "br"],
        "result" => [
          location(%{code: 2076, name: "Brazil", parent: nil, country_code: "BR", type: "Country"}),
          location(%{
            code: 1_001_773,
            name: "Sao Paulo,State of Sao Paulo,Brazil",
            parent: 20_106,
            country_code: "BR",
            type: "City"
          })
        ]
      }
    })
  end

  defp languages_body do
    envelope(%{
      cost: 0,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0,
        "path" => ["v3", "keywords_data", "google_ads", "languages"],
        "result" => [
          %{"language_name" => "Arabic", "language_code" => "ar"},
          %{"language_name" => "Portuguese", "language_code" => "pt"},
          %{"language_name" => nil, "language_code" => "xx"}
        ]
      }
    })
  end

  defp stub_json(body, status \\ 200) do
    test_pid = self()

    Req.Test.stub(HTTP, fn conn ->
      {:ok, request_body, conn} = Plug.Conn.read_body(conn)

      send(test_pid, {
        :request,
        %{
          method: conn.method,
          path: conn.request_path,
          body: request_body,
          authorization: conn |> Plug.Conn.get_req_header("authorization") |> List.first()
        }
      })

      conn
      |> Plug.Conn.put_status(status)
      |> Req.Test.json(body)
    end)
  end

  defp envelope(%{cost: cost, task: task}) do
    %{
      "version" => "0.1.20231117",
      "status_code" => 20_000,
      "status_message" => "Ok.",
      "time" => "1.8776 sec.",
      "cost" => cost,
      "tasks_count" => 1,
      "tasks_error" => 0,
      "tasks" => [Map.merge(%{"id" => "11302008-1535-0368-0000-000000000000", "time" => "1.8 sec."}, task)]
    }
  end

  defp keywords_for_keywords_body do
    envelope(%{
      cost: 0.09,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.09,
        "result_count" => 2,
        "path" => ["v3", "keywords_data", "google_ads", "keywords_for_keywords", "live"],
        "data" => %{"api" => "keywords_data", "function" => "keywords_for_keywords", "se" => "google_ads"},
        "result" => [
          %{
            "keyword" => "buty do biegania",
            "location_code" => 2616,
            "language_code" => "pl",
            "search_partners" => false,
            "competition" => "HIGH",
            "competition_index" => 100,
            "search_volume" => 27_100,
            "low_top_of_page_bid" => 0.21,
            "high_top_of_page_bid" => 0.74,
            "cpc" => 0.38,
            "monthly_searches" => [
              %{"year" => 2026, "month" => 10, "search_volume" => 22_200},
              %{"year" => 2026, "month" => 9, "search_volume" => 27_100}
            ],
            "keyword_annotations" => %{"concepts" => nil}
          },
          %{
            "keyword" => "buty do biegania damskie",
            "location_code" => 2616,
            "language_code" => "pl",
            "search_partners" => false,
            "competition" => nil,
            "competition_index" => nil,
            "search_volume" => nil,
            "low_top_of_page_bid" => nil,
            "high_top_of_page_bid" => nil,
            "cpc" => nil,
            "monthly_searches" => nil,
            "keyword_annotations" => %{"concepts" => nil}
          }
        ]
      }
    })
  end

  defp search_volume_body do
    envelope(%{
      cost: 0.09,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.09,
        "result_count" => 2,
        "path" => ["v3", "keywords_data", "google_ads", "search_volume", "live"],
        "data" => %{"api" => "keywords_data", "function" => "search_volume", "se" => "google_ads"},
        "result" => [
          %{
            "keyword" => "kup laptop",
            "spell" => nil,
            "location_code" => 2616,
            "language_code" => "pl",
            "search_partners" => false,
            "competition" => "HIGH",
            "competition_index" => 100,
            "search_volume" => 2900,
            "low_top_of_page_bid" => 1.69,
            "high_top_of_page_bid" => 10.04,
            "cpc" => 7.95,
            "monthly_searches" => [
              %{"year" => 2026, "month" => 10, "search_volume" => 2400},
              %{"year" => 2026, "month" => 9, "search_volume" => 2900}
            ]
          },
          %{
            "keyword" => "tani laptop",
            "spell" => nil,
            "location_code" => 2616,
            "language_code" => "pl",
            "search_partners" => false,
            "competition" => "MEDIUM",
            "competition_index" => 55,
            "search_volume" => 1300,
            "low_top_of_page_bid" => 0.5,
            "high_top_of_page_bid" => 2.1,
            "cpc" => 1.2,
            "monthly_searches" => [%{"year" => 2026, "month" => 10, "search_volume" => 1300}]
          }
        ]
      }
    })
  end

  defp serp_body do
    serp_body_with_items([
      %{
        "type" => "paid",
        "rank_group" => 1,
        "rank_absolute" => 1,
        "domain" => "www.ads.example",
        "title" => "Ad",
        "url" => "https://www.ads.example/"
      },
      %{
        "type" => "organic",
        "rank_group" => 1,
        "rank_absolute" => 2,
        "page" => 1,
        "position" => "left",
        "domain" => "www.example.pl",
        "title" => "Buty do biegania – sklep",
        "url" => "https://www.example.pl/buty-do-biegania",
        "description" => "Szeroki wybór butów..."
      },
      %{
        "type" => "organic",
        "rank_group" => 2,
        "rank_absolute" => 3,
        "page" => 1,
        "position" => "left",
        "domain" => "dirmoon-test.example",
        "title" => "Ranking butów",
        "url" => "https://dirmoon-test.example/buty",
        "description" => "..."
      }
    ])
  end

  defp serp_body_with_items(items) do
    envelope(%{
      cost: 0.002,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.002,
        "result_count" => 1,
        "path" => ["v3", "serp", "google", "organic", "live", "advanced"],
        "data" => %{"api" => "serp", "se" => "google", "se_type" => "organic"},
        "result" => [
          %{
            "keyword" => "buty do biegania",
            "type" => "organic",
            "se_domain" => "google.pl",
            "location_code" => 2616,
            "language_code" => "pl",
            "items_count" => Enum.count(items),
            "items" => items
          }
        ]
      }
    })
  end

  defp organic_item(position) do
    %{
      "type" => "organic",
      "rank_group" => position,
      "rank_absolute" => position,
      "domain" => "strona-#{position}.example",
      "title" => "Wynik #{position}",
      "url" => "https://strona-#{position}.example/"
    }
  end

  defp ranked_request do
    %{domain: "hotel-dla-psow-testowy.example", location_code: 2616, language_code: "pl", limit: 100}
  end

  defp indexed_request do
    %{domain: "hotel-dla-psow-testowy.example", location_code: 1_011_700, language_code: "pl"}
  end

  defp ranked_body do
    ranked_body_with_items([
      ranked_item(%{phrase: "hotel dla psów gdańsk", position: 3, path: "/gdansk", search_volume: 320}),
      ranked_item(%{phrase: "opieka nad psem", position: 14, path: "/opieka", search_volume: nil})
    ])
  end

  defp ranked_body_with_items(items) do
    envelope(%{
      cost: 0.0144,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.0144,
        "result_count" => 1,
        "path" => ["v3", "dataforseo_labs", "google", "ranked_keywords", "live"],
        "data" => %{"api" => "dataforseo_labs", "function" => "ranked_keywords", "se_type" => "google"},
        "result" => [
          %{
            "target" => "hotel-dla-psow-testowy.example",
            "location_code" => 2616,
            "language_code" => "pl",
            "total_count" => 2,
            "items_count" => if(is_list(items), do: Enum.count(items), else: 0),
            "items" => items
          }
        ]
      }
    })
  end

  defp ranked_item(%{phrase: phrase, position: position, path: path, search_volume: search_volume}) do
    %{
      "se_type" => "google",
      "keyword_data" => %{"keyword" => phrase, "keyword_info" => %{"search_volume" => search_volume}},
      "ranked_serp_element" => %{
        "serp_item" => %{
          "type" => "organic",
          "rank_group" => position,
          "rank_absolute" => position + 1,
          "url" => "https://hotel-dla-psow-testowy.example" <> path,
          "relative_url" => path,
          "domain" => "hotel-dla-psow-testowy.example"
        }
      }
    }
  end

  defp site_search_body(result_fields) do
    envelope(%{
      cost: 0.01,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.01,
        "result_count" => 1,
        "path" => ["v3", "serp", "google", "organic", "live", "advanced"],
        "data" => %{"api" => "serp", "se" => "google", "se_type" => "organic"},
        "result" => [
          Map.merge(
            %{"keyword" => "site:hotel-dla-psow-testowy.example", "type" => "organic", "items_count" => 0, "items" => []},
            result_fields
          )
        ]
      }
    })
  end

  defp linking_sites_body(items) do
    envelope(%{
      cost: 0.024072,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.024072,
        "result_count" => 1,
        "path" => ["v3", "backlinks", "bulk_referring_domains", "live"],
        "data" => %{"api" => "backlinks", "function" => "bulk_referring_domains"},
        "result" => [%{"items_count" => length(items), "items" => items}]
      }
    })
  end

  defp linking_sites_item(target, referring_main_domains) do
    %{
      "target" => target,
      "referring_domains" => referring_main_domains,
      "referring_domains_nofollow" => 0,
      "referring_main_domains" => referring_main_domains,
      "referring_main_domains_nofollow" => 0
    }
  end

  defp business_request do
    %{name: "Hotel dla psów Testowy", location_code: 1_011_700, language_code: "pl"}
  end

  defp business_info_body(items) do
    envelope(%{
      cost: 0.0054,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0.0054,
        "result_count" => 1,
        "path" => ["v3", "business_data", "google", "my_business_info", "live"],
        "data" => %{"api" => "business_data", "function" => "my_business_info", "se" => "google"},
        "result" => [
          %{
            "keyword" => "Hotel dla psów Testowy",
            "location_code" => 1_011_700,
            "language_code" => "pl",
            "item_types" => ["google_business_info"],
            "items_count" => if(is_list(items), do: Enum.count(items), else: 0),
            "items" => items
          }
        ]
      }
    })
  end

  defp business_item do
    %{
      "type" => "google_business_info",
      "title" => "Hotel dla psów Testowy",
      "category" => "Hotel dla zwierząt",
      "address" => "ul. Testowa 1, 80-001 Gdańsk",
      "phone" => "+48 500 000 000",
      "url" => "https://www.hotel-dla-psow-testowy.example/",
      "domain" => "www.hotel-dla-psow-testowy.example",
      "rating" => %{"rating_type" => "Max5", "value" => 4.6, "votes_count" => 38, "rating_max" => nil},
      "is_claimed" => true
    }
  end

  defp failed_task_body(%{status_code: status_code, status_message: status_message}) do
    %{
      envelope(%{
        cost: 0,
        task: %{
          "status_code" => status_code,
          "status_message" => status_message,
          "cost" => 0,
          "result_count" => 0,
          "path" => ["v3"],
          "data" => %{},
          "result" => nil
        }
      })
      | "tasks_error" => 1
    }
  end

  defp task_without_message(tasks), do: Enum.map(tasks, &Map.delete(&1, "status_message"))

  defp locations_body do
    envelope(%{
      cost: 0,
      task: %{
        "status_code" => 20_000,
        "status_message" => "Ok.",
        "cost" => 0,
        "result_count" => 5,
        "path" => ["v3", "keywords_data", "google_ads", "locations", "pl"],
        "data" => %{"api" => "keywords_data", "function" => "locations", "se" => "google_ads"},
        "result" => [
          location(%{code: 2616, name: "Poland", parent: nil, type: "Country"}),
          location(%{code: 20_855, name: "Masovian Voivodeship,Poland", parent: 2616, type: "Region"}),
          location(%{code: 1_011_615, name: "Warsaw,Masovian Voivodeship,Poland", parent: 20_855, type: "City"}),
          location(%{code: 1_011_700, name: "Gdańsk,Pomeranian Voivodeship,Poland", parent: 20_856, type: "City"}),
          location(%{code: 1_011_800, name: "Łódź,Lodz Voivodeship,Poland", parent: 20_857, type: "City"})
        ]
      }
    })
  end

  defp location(%{code: code, name: name, parent: parent, type: type} = fields) do
    %{
      "location_code" => code,
      "location_name" => name,
      "location_code_parent" => parent,
      "country_iso_code" => Map.get(fields, :country_code, "PL"),
      "location_type" => type
    }
  end
end
