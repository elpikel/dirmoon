defmodule DirmoonWeb.ResultsLiveTest do
  use DirmoonWeb.ConnCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Phoenix.LiveViewTest

  alias Dirmoon.Accounts.Membership
  alias Dirmoon.Billing
  alias Dirmoon.Format
  # The answer view
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Pages.Page
  alias Dirmoon.Phrases.Rejection
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.PriceChecks
  alias Dirmoon.PriceChecks.CompetitorOffer
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Repo
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.SiteScans
  alias Dirmoon.Workers.CheckCompetitorPrices
  alias Dirmoon.Workers.FailOrphanedWork
  alias Dirmoon.Workers.WriteBrief
  alias DirmoonWeb.RunDisplay

  @brief_word ~r/\bbriefs?\b/i

  test "the results open with the answer: the headline as the page's h1 and three facts, leaving Rejected Niches out",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    demand = cut_off(:skip_below) + 40
    go_niche(run, demand, %{name: "Nisza startowa testowa"})
    rejected = insert(:niche, run: run, status: :rejected)
    phrase_in_niche(run, rejected, %{volume: cut_off(:many_from), cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(
             view,
             "#app-main #results #answer h1#results-headline",
             "Yes, people search for this, but not many."
           )

    assert has_element?(view, "#answer-fact-demand [data-part=value]", "#{Format.integer(demand)} times a month")

    assert has_element?(
             view,
             "#answer-fact-demand [data-part=note]",
             "in Poland · Added up from 1 search about your idea"
           )

    assert has_element?(view, "#answer-fact-value [data-part=value]", "No sign of it: nobody pays Google for ads on this")
    assert has_element?(view, "#answer-fact-first_page [data-part=value]", "Yes, for the one I checked")

    assert has_element?(view, "#view-answer[aria-current=page]", "Answer")
    assert current_tab_count(view) == 1

    assert has_element?(
             view,
             "#results-headline > [data-part=underline] svg[data-part=stroke] path.stroke-accent"
           )

    assert element_text(view, "#results-headline [data-part=underline]") == "Yes, people search for this"
    refute has_element?(view, "#answer-facts .text-accent, #answer-facts .bg-accent")
    assert visible_label_count(view, "Answer") == 1
    refute has_element?(view, "#results .sr-only", "Answer")
    refute has_element?(view, "#niche-breadcrumb")
    refute has_element?(view, "#view-answer [data-part=count]")
    assert has_element?(view, "#view-niches [data-part=count]", "1")
    assert has_element?(view, "#app-nav #nav-runs[aria-current=page]")
    refute has_element?(view, "#niche-detail")
    refute has_element?(view, "#results", "out of 10")
  end

  test "the answer says its headline once, with no label above it, no paragraph under it and no status row repeating it",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    start = go_niche(run, cut_off(:skip_below) + 40, %{name: "Nisza powtórek testowa"})
    headline = "Yes, people search for this, but not many."

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#results-headline", headline)
    assert has_element?(view, "#app-status #run-asked", "You asked:")
    refute has_element?(view, "#app-status", headline)
    refute has_element?(view, "#app-status", start.name)
    refute has_element?(view, "#answer span", ~r/the answer/i)
    refute has_element?(view, "#answer-paragraph")
    refute has_element?(view, "#answer-no-niches-note")
    assert [_before, _after] = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.text() |> String.split(headline)
  end

  test "every ready results view and a topic's own page show what you asked about in the status row, not in the body",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    description = "Naprawa rowerów z dojazdem do klienta w Gdańsku."
    run = awaiting_choice_run(scope, %{description: description, city: "Gdańsk"})
    niche = go_niche(run, cut_off(:skip_below) + 40, %{})

    for query <- [[view: "answer"], [view: "topics"], [view: "phrases"], [view: "rejected"], [niche: niche.id]] do
      {:ok, view, html} = live(conn, ~p"/app/runs/#{run}/results?#{query}")

      assert has_element?(view, "#app-status #run-asked > span:first-child", "You asked:")
      assert has_element?(view, "#app-status #run-asked #run-description[title='#{description}']", description)
      assert has_element?(view, "#app-status #run-asked #run-market", "Gdańsk, Poland · Polish")
      refute has_element?(view, "#results-status-line")
      refute has_element?(view, "#run-parameters")
      refute has_element?(view, "#app-main #run-asked")
      refute has_element?(view, "#app-status", niche.name)
      refute html =~ "Here is what I found."
      refute html =~ ~r/what you asked about/i
      assert has_element?(view, "#results > #results-views:first-child")
    end
  end

  test "a long description is clamped in the status row and opens in full with show all, and closes with show less",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    description =
      "Wypożyczalnia rowerów cargo dla rodzin i małych firm, z dowozem pod drzwi, ubezpieczeniem i fotelikami dla dzieci, " <>
        "otwarta przez cały rok, także w weekendy i święta."

    run = awaiting_choice_run(scope, %{description: description})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert String.length(description) > 160
    assert has_element?(view, "#run-description.line-clamp-4.sm\\:line-clamp-2", description)

    assert has_element?(
             view,
             "#run-asked button#run-description-toggle[type=button][aria-expanded=false][aria-controls=run-description]",
             "Show all"
           )

    view |> element("#run-description-toggle") |> render_click()

    refute has_element?(view, "#run-description.line-clamp-4")
    assert has_element?(view, "#run-description", description)
    assert has_element?(view, "#run-description-toggle[aria-expanded=true]", "Show less")

    view |> element("#run-description-toggle") |> render_click()

    assert has_element?(view, "#run-description.line-clamp-4")
    assert has_element?(view, "#run-description-toggle[aria-expanded=false]", "Show all")
  end

  test "a description of more than two lines gets the show all button, a short one gets none", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    three_lines = awaiting_choice_run(scope, %{description: "Rowery.\nNaprawa.\nDojazd."})
    two_lines = awaiting_choice_run(scope, %{description: "Rowery cargo.\nWypożyczalnia."})
    niche_with_search(run: three_lines)
    niche_with_search(run: two_lines)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{three_lines}/results")
    assert has_element?(view, "#run-description-toggle", "Show all")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{two_lines}/results")
    assert has_element?(view, "#run-description.line-clamp-4")
    assert has_element?(view, "#run-market", "Poland · Polish")
    refute has_element?(view, "#run-market", ",")
    refute has_element?(view, "#run-description-toggle")
    refute has_element?(view, "#app-status button")
  end

  test "once results are ready the top bar says results, not the description, and a new idea has no mode note",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{description: "Naprawa rowerów w Gdańsku. Z dojazdem.", city: "Gdańsk"})
    niche = niche_with_search(run: run)

    for path <- [~p"/app/runs/#{run}/results", ~p"/app/runs/#{run}/results?#{[niche: niche.id]}"] do
      {:ok, view, _html} = live(conn, path)

      assert element_text(view, "#app-context") == "/ results"
      refute has_element?(view, "#app-context", "Naprawa")
      refute has_element?(view, "#app-note")
      refute has_element?(view, "#run-domain")
    end
  end

  test "a stored Existing Site run keeps its mode note and shows its domain after the market", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "rowery-testowe.pl", city: "Gdańsk"})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#app-status #app-note", "Existing site")
    assert has_element?(view, "#app-status #run-market + #run-domain", "rowery-testowe.pl")
    assert has_element?(view, "#run-market", "Gdańsk, Poland · Polish")
  end

  test "Start Here presents its Niche as the topic's own page does: the same decision card, then the same three closed rows",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run, name: "Nisza na start", reading: "Zdanie pierwsze. Zdanie drugie.")
    trend = monthly_trend(2025, List.duplicate(100, 6) ++ List.duplicate(330, 6))
    top = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 20, cpc: "0.80", trend: trend})
    insert(:serp_assessment, run: run, phrase: top.phrase, labels: labels(%{"blog" => 6, "forum" => 4}))
    Enum.each([4, 3, 2, 1], &phrase_in_niche(run, niche, %{volume: &1, cpc: nil}))
    runner_up = go_niche(run, cut_off(:skip_below), %{})
    skipped = niche_with_search(run: run)

    {:ok, answer_view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    {:ok, page_view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             answer_view,
             "#start-here[data-niche-id='#{niche.id}'] > div:first-child > h2#start-here-heading",
             "Your best chance"
           )

    assert has_element?(
             answer_view,
             "#start-here-heading + #start-here-intro",
             "Of everything people search for about your idea, this is where you're most likely to get customers from Google."
           )

    refute has_element?(answer_view, "#start-here-heading", "though not an easy one")
    assert has_element?(answer_view, "#start-here #niche-decision.shadow-prompt")
    refute has_element?(page_view, "#niche-decision.shadow-prompt")
    assert has_element?(answer_view, "#start-here > div:first-child + #niche-decision + #niche-evidence")
    assert has_element?(answer_view, "#niche-decision h2#niche-name", "Nisza na start")
    assert has_element?(page_view, "#niche-decision h1#niche-name", "Nisza na start")
    assert has_element?(answer_view, "#niche-decision[data-kind=go]")
    refute has_element?(answer_view, "#niche-label")
    refute element_text(answer_view, "#niche-decision") =~ "Best chance"
    assert has_element?(page_view, "#niche-decision[data-kind=go] #niche-label.text-app-good", "Best chance")

    assert has_element?(answer_view, "#niche-decision > #niche-facts:last-child")
    assert lime_buttons(answer_view) == 0

    for part <- ["#niche-name", "#niche-facts"] do
      assert element_text(answer_view, "#niche-decision #{part}") == element_text(page_view, "#niche-decision #{part}")
    end

    assert element_text(page_view, "#niche-verdict") ==
             String.replace(
               element_text(answer_view, "#niche-verdict"),
               "Google's first page",
               "Google's first page (the first 10 results it shows)"
             )

    assert element_text(answer_view, "#niche-evidence") == element_text(page_view, "#niche-evidence")

    for row <- ["phrases", "first-pages", "prices"] do
      assert has_element?(answer_view, "#start-here #niche-evidence-#{row}:not([open])")
    end

    assert has_element?(answer_view, "#niche-evidence-phrases #niche-reading", "Zdanie pierwsze. Zdanie drugie.")
    assert has_element?(answer_view, "#niche-evidence-phrases #niche-trend-first", "Jan 2025 · 100")
    assert has_element?(answer_view, "#niche-phrases-#{top.id}", top.phrase.phrase)
    refute has_element?(answer_view, "#start-here a[href*='niche=']")
    refute has_element?(answer_view, "#reject-niche")
    refute has_element?(page_view, "#reject-niche")
    refute element_text(page_view, "#results") =~ "isn't for me"

    assert has_element?(answer_view, "#runner-up-#{runner_up.id}")
    assert has_element?(answer_view, "#skip-niche-#{skipped.id}")
    ids = answer_view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("[id]") |> LazyHTML.attribute("id")
    assert ids == Enum.uniq(ids)
  end

  test "with no Go topic Start Here is the best chance, though not an easy one, and its card keeps its label",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    start = harder_niche(run, skip_below + 40, labels(%{"direct_competitor" => 7, "portal" => 3}))
    runner_up = harder_niche(run, skip_below, labels(%{"direct_competitor" => 7, "portal" => 3}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(
             view,
             "#start-here[data-niche-id='#{start.id}'] #start-here-heading",
             "Your best chance, though not an easy one"
           )

    assert has_element?(
             view,
             "#start-here-intro",
             "None of these is easy to get onto Google's first page. This is the one where you have the most room on Google."
           )

    assert has_element?(
             view,
             "#start-here #niche-decision[data-kind=harder] #niche-label.text-app-warn",
             "Hard to get in"
           )

    refute has_element?(view, "#niche-decision.shadow-prompt")

    assert has_element?(view, "#runners-up h2", "Also worth going after")
    assert has_element?(view, "#runner-up-#{runner_up.id}")

    assert has_element?(view, "#start-here-heading", "Your best chance")
  end

  test "no results view says Start here, Then these or My pick", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    start = go_niche(run, skip_below + 40, %{})
    go_niche(run, skip_below + 30, %{})
    harder_niche(run, skip_below + 20, labels(%{"direct_competitor" => 7, "portal" => 3}))
    niche_with_search(run: run)

    for path <- [
          ~p"/app/runs/#{run}/results",
          ~p"/app/runs/#{run}/results?view=topics",
          ~p"/app/runs/#{run}/results?#{[niche: start.id]}"
        ] do
      {:ok, view, _html} = live(conn, path)

      text = element_text(view, "#results")

      refute text =~ ~r/start here|then these|my pick|start with/i
    end
  end

  test "the trend line is left out with fewer than two months of Trend, and an unmeasured search shows a dash",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: nil, trend: monthly_trend(2025, [70])})
    unmeasured = insert(:run_phrase, run: run, niche: niche)

    for path <- [~p"/app/runs/#{run}/results", ~p"/app/runs/#{run}/results?#{[niche: niche.id]}"] do
      {:ok, view, _html} = live(conn, path)

      assert has_element?(view, "#niche-label", "First page not checked")
      refute has_element?(view, "#niche-trend")
      refute has_element?(view, "#niche-fact-season")
      assert has_element?(view, "#niche-phrases-#{unmeasured.id}", "too few to measure")
    end
  end

  test "twelve months with the same searches draw a flat line at mid-height", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    trend = monthly_trend(2025, List.duplicate(cut_off(:skip_below), 12))
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: nil, trend: trend})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(
             view,
             ~s(#start-here #niche-trend-line polyline[points="0.0,27.0 20.0,27.0 40.0,27.0 60.0,27.0 80.0,27.0 100.0,27.0 120.0,27.0 140.0,27.0 160.0,27.0 180.0,27.0 200.0,27.0 220.0,27.0"])
           )

    assert has_element?(view, ~s(#niche-trend-line circle[cx="220.0"][cy="27.0"]))
  end

  test "the opened Niche's searches row draws its monthly searches above the table", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    trend = monthly_trend(2025, [90, 60])
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: nil, trend: trend})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             ~s(#niche-evidence-phrases #niche-trend-line[role=img][aria-label="Monthly searches went from 90 in January 2025 to 60 in February 2025"])
           )

    assert has_element?(view, "#niche-evidence-phrases #niche-trend + div table")
    assert has_element?(view, "#niche-trend-first", "Jan 2025 · 90")
    assert has_element?(view, "#niche-trend-last", "Feb 2025 · 60")
  end

  test "a run judged on its city names the city, shows city figures and says the city in the skip list",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{city: "Płock", city_location_code: 9_990_778})
    niche = insert(:niche, run: run)
    city_demand = cut_off(:city_skip_below) + 4
    checked = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 900, cpc: nil})
    insert(:metrics, phrase: checked.phrase, location_code: 9_990_778, search_volume: city_demand, cpc: nil)
    skipped = niche_with_search(run: run, name: "Nisza bez wyszukiwań")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-fact-demand [data-part=note]", "in Płock · ")
    assert has_element?(view, "#start-here #niche-phrases-#{checked.id}", Format.integer(city_demand))

    assert skip_row_text(view, skipped) == "Nisza bez wyszukiwań — almost nobody searches for it in Płock"
  end

  test "a whole-world run says people worldwide search, where its first pages come from and worldwide in the skip list",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = whole_world_run(scope)
    demand = cut_off(:skip_below) + 10
    go_niche(run, demand, %{})
    nobody = insert(:niche, run: run, name: "Topic nobody searches")
    phrase_in_niche(run, nobody, %{volume: 3, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-fact-demand [data-part=value]", "#{Format.integer(demand + 3)} times a month")
    assert has_element?(view, "#answer-fact-demand [data-part=note]", "worldwide · ")

    assert has_element?(
             view,
             "#answer #answer-world-note",
             "Searches are counted worldwide. The first 10 results Google shows are the ones people in the United States see."
           )

    assert skip_row_text(view, nobody) ==
             "Topic nobody searches — almost nobody searches for it: 3 times a month worldwide"

    assert has_element?(view, "#app-status #run-market", "Whole world · English")
  end

  test "a whole-world run where Google measures no search says so worldwide in the first tile", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = whole_world_run(scope)
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-fact-demand [data-part=value]", "Almost none: too few for Google to measure")

    assert has_element?(
             view,
             "#answer-fact-demand [data-part=note]",
             "worldwide · Google's figures show no searches a month about your idea. They are rounded, so a few may still happen."
           )
  end

  test "a country run where Google measures no search names the country, with its article, in the first tile",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{country_name: "United States"})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-fact-demand [data-part=value]", "Almost none: too few for Google to measure")

    assert has_element?(
             view,
             "#answer-fact-demand [data-part=note]",
             "in the United States · Google's figures show no searches a month about your idea. They are rounded, so a few may still happen."
           )
  end

  test "a country run's answer has no worldwide note", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-fact-demand [data-part=note]", "in Poland · ")
    refute has_element?(view, "#answer-world-note")
    refute has_element?(view, "#answer-no-niches-note")
  end

  test "a whole-world Niche's detail heads its searches Worldwide and notes where its first pages come from",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = whole_world_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-phrases-country", "Worldwide")
    refute has_element?(view, "#niche-phrases-city")
    assert has_element?(view, "#niche-fact-demand [data-part=note]", "people search for this worldwide")
    assert has_element?(view, "#niche-verdict", "People worldwide search for this about")

    assert has_element?(
             view,
             "#niche-evidence-first-pages #niche-world-note",
             "Searches are counted worldwide. The first 10 results Google shows are the ones people in the United States see."
           )
  end

  test "a run judged on its city lists Start Here's searches by how often they are typed in the city, highest first",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{city: "Płock", city_location_code: 9_990_779})
    niche = insert(:niche, run: run)
    country_volumes = [900, 800, 700, 600, 500]
    city_volumes = [nil, 15, 60, 40, 90]

    [no_city, fifteen, sixty, forty, ninety] =
      country_volumes
      |> Enum.zip(city_volumes)
      |> Enum.map(fn {country_volume, city_volume} ->
        run_phrase = phrase_in_niche(run, niche, %{volume: country_volume, cpc: nil})

        if city_volume,
          do: insert(:metrics, phrase: run_phrase.phrase, location_code: 9_990_779, search_volume: city_volume)

        run_phrase
      end)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert niche_phrase_ids(view) == Enum.map([ninety, sixty, forty, fifteen, no_city], &"niche-phrases-#{&1.id}")
  end

  test "each view marks its own tab, and only that one, as the current page", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})

    for {view_param, view_link} <- [
          {"answer", "#view-answer"},
          {"topics", "#view-niches"},
          {"phrases", "#view-phrases"},
          {"rejected", "#view-rejected"}
        ] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[view: view_param]}")

      assert has_element?(view, "#{view_link}[aria-current=page].bg-app-selected.relative")

      assert has_element?(
               view,
               "#{view_link} > [data-part=current-bar][aria-hidden=true].bg-accent.rounded-pill.h-\\[3px\\]"
             )

      assert view
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("#results-views [data-part=current-bar]")
             |> Enum.count() == 1

      assert current_tab_count(view) == 1
      refute has_element?(view, "#niche-breadcrumb")
      assert has_element?(view, "#app-nav #nav-runs[aria-current=page]")
    end
  end

  test "a topic's page sits under All topics, whichever view its address names, with a breadcrumb back to them",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{name: "Nisza otwarta testowa"})

    for params <- [
          [view: "topics", niche: niche.id],
          [view: "answer", niche: niche.id],
          [view: "phrases", niche: niche.id],
          [view: "rejected", niche: niche.id],
          [niche: niche.id]
        ] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{params}")

      assert has_element?(view, "#niche-detail h1", "Nisza otwarta testowa")
      assert has_element?(view, "#view-niches[aria-current=page].bg-app-selected")
      assert current_tab_count(view) == 1
      assert has_element?(view, "#app-nav #nav-runs[aria-current=page]")
      assert element_text(view, "#app-context") == "/ results"

      assert has_element?(
               view,
               ~s(nav#niche-breadcrumb[aria-label=Breadcrumb] a#niche-breadcrumb-parent[href="/app/runs/#{run.id}/results?view=topics"]),
               "What people look for"
             )

      assert has_element?(view, "#niche-breadcrumb #niche-breadcrumb-current[aria-current=page]", "Nisza otwarta testowa")
      refute has_element?(view, "#niche-breadcrumb-parent[aria-current]")
      refute element_text(view, "#results") =~ "Back to"

      view |> element("#niche-breadcrumb-parent") |> render_click()

      assert_patch(view, "/app/runs/#{run.id}/results?view=topics")
      assert has_element?(view, "#niches-view")
      assert has_element?(view, "#view-niches[aria-current=page]")
      assert current_tab_count(view) == 1
      refute has_element?(view, "#niche-breadcrumb")
    end
  end

  test "up to three more Go or Harder Niches follow as cards, with a link to the rest", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    start = go_niche(run, skip_below + 50, %{})
    second = go_niche(run, skip_below + 40, %{name: "Nisza druga dobra"})
    third = go_niche(run, skip_below + 30, %{})
    strong = harder_niche(run, skip_below + 900, labels(%{"direct_competitor" => 7, "portal" => 3}))
    unchecked = harder_niche(run, skip_below + 800, nil)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here[data-niche-id='#{start.id}']")
    assert has_element?(view, "#runners-up h2", "Also worth going after")
    assert has_element?(view, "#runners-up article:nth-child(1)#runner-up-#{second.id}")
    assert has_element?(view, "#runners-up article:nth-child(2)#runner-up-#{third.id}")
    assert has_element?(view, "#runners-up article:nth-child(3)#runner-up-#{strong.id}")
    refute has_element?(view, "#runner-up-#{unchecked.id}")
    refute has_element?(view, "#runner-up-#{start.id}")

    assert has_element?(
             view,
             "#runner-up-#{second.id} [data-part=label].text-app-good",
             "Good chance · typed #{Format.integer(skip_below + 40)} times a month"
           )

    assert has_element?(view, "#runner-up-#{second.id} h3", "Nisza druga dobra")
    assert has_element?(view, "#runner-up-#{second.id} [data-part=competition]", "Of the 10 results I checked")

    assert has_element?(
             view,
             "#runner-up-#{strong.id} [data-part=label].text-app-warn",
             "Hard to get in · typed #{Format.integer(skip_below + 900)} times a month"
           )

    assert has_element?(
             view,
             ~s(#runners-up-more[href="/app/runs/#{run.id}/results?view=topics"]),
             "See 1 more"
           )

    refute has_element?(view, "#skip-list")
    assert lime_buttons(view) == 0

    for runner_up <- [second, third, strong] do
      assert has_element?(
               view,
               ~s(a#runner-up-#{runner_up.id}-open[href="/app/runs/#{run.id}/results?niche=#{runner_up.id}&view=topics"])
             )
    end

    view |> element("#runner-up-#{second.id}-open", "See the details") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?niche=#{second.id}&view=topics")
    assert has_element?(view, "#niche-detail h1", "Nisza druga dobra")
    assert has_element?(view, "#view-niches[aria-current=page]")
  end

  test "with Start Here and one card there is no link to more topics", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below) + 10, %{})
    other = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#runner-up-#{other.id}")
    refute has_element?(view, "#runners-up-more")
  end

  test "the Skip topics are a plain list: each name links to its topic, then how often people search for it",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    go_niche(run, skip_below, %{})
    low = insert(:niche, run: run, name: "Nisza mało szukana")
    phrase_in_niche(run, low, %{volume: skip_below - 1, cpc: nil})
    empty = niche_with_search(run: run, name: "Nisza pusta")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#skip-list h2", "Don't spend time on these")

    assert skip_row_text(view, low) ==
             "Nisza mało szukana — almost nobody searches for it: #{Format.integer(skip_below - 1)} times a month in Poland"

    assert skip_row_text(view, empty) == "Nisza pusta — almost nobody searches for it in Poland"

    assert has_element?(
             view,
             ~s(#skip-niche-#{low.id} a#skip-niche-#{low.id}-open.font-medium[href="/app/runs/#{run.id}/results?niche=#{low.id}&view=topics"]),
             "Nisza mało szukana"
           )

    refute has_element?(view, "#skip-list-rule")
    refute has_element?(view, "#skip-list .rounded-pill")
    refute has_element?(view, "#skip-list", "visitors")
    refute has_element?(view, "#skip-list", "a page")
    refute has_element?(view, "#skip-list", Format.integer(skip_below))
    refute has_element?(view, "#runners-up")

    view |> element("#skip-niche-#{empty.id}-open") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?niche=#{empty.id}&view=topics")
    assert has_element?(view, "#niche-detail h1", "Nisza pusta")
    assert has_element?(view, "#view-niches[aria-current=page]")
  end

  test "a single Skip topic is listed on its own", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    only = niche_with_search(run: run, name: "Nisza jedyna do pominięcia")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#skip-list li") |> Enum.count() == 1
    assert skip_row_text(view, only) == "Nisza jedyna do pominięcia — almost nobody searches for it in Poland"
  end

  test "a skip topic typed once a month says 1 time a month", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    once = insert(:niche, run: run, name: "Nisza szukana raz")
    phrase_in_niche(run, once, %{volume: 1, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert skip_row_text(view, once) == "Nisza szukana raz — almost nobody searches for it: 1 time a month in Poland"
  end

  test "the skip list names a country that takes an article with it", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{country_name: "United States", language_name: "English"})
    go_niche(run, cut_off(:skip_below), %{})
    first = niche_with_search(run: run, name: "Topic one to skip")
    second = insert(:niche, run: run, name: "Topic two to skip")
    phrase_in_niche(run, second, %{volume: 2, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert skip_row_text(view, first) == "Topic one to skip — almost nobody searches for it in the United States"

    assert skip_row_text(view, second) ==
             "Topic two to skip — almost nobody searches for it: 2 times a month in the United States"
  end

  test "a long skip topic name wraps inside its row on a phone", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    long = niche_with_search(run: run, name: String.duplicate("Bardzodługanazwanieszukanejniszy", 3))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#skip-niche-#{long.id}.min-w-0.break-words")
  end

  test "with no Go or Harder Niche there is no Start Here: the answer and the skip list", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    low = insert(:niche, run: run)
    phrase_in_niche(run, low, %{volume: cut_off(:skip_below) - 1, cpc: "0.40"})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#results-headline", "Google shows almost no searches for this.")
    refute has_element?(view, "#results-headline [data-part=underline]")
    refute has_element?(view, "#answer .stroke-accent")
    assert has_element?(view, "#app-status #run-asked")
    assert has_element?(view, "#answer-fact-value [data-part=value]", "$0.40 for one click")
    assert has_element?(view, "#skip-niche-#{low.id}")
    refute has_element?(view, "#start-here")
    refute has_element?(view, "#niche-decision")
    refute has_element?(view, "#niche-evidence")
    refute has_element?(view, "#runners-up")
    assert lime_buttons(view) == 0
  end

  test "with every Niche rejected the answer says there is no topic left and links to the searches", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    rejected = insert(:niche, run: run, status: :rejected)
    phrase_in_niche(run, rejected, %{volume: cut_off(:skip_below), cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer[data-band=no_niches] #results-headline", "Nothing is left to choose from.")
    refute has_element?(view, "#results-headline [data-part=underline]")

    assert has_element?(
             view,
             "#answer #answer-no-niches-note",
             "Nothing is left to choose from. Every search I found, and why I left some out, is in the other views."
           )

    assert has_element?(view, "#app-status #run-asked")
    assert has_element?(view, ~s(#answer-sources-phrases[href="/app/runs/#{run.id}/results?view=phrases"]))
    refute has_element?(view, "#answer-facts")
    refute has_element?(view, "#start-here")
    refute has_element?(view, "#skip-list")
    refute has_element?(view, "#skip-niche-#{rejected.id}")
  end

  test "the footer says where the numbers come from and links to both lists of searches with their counts", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})
    phrase_in_niche(run, niche, %{volume: 5, cpc: nil})
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer-sources", "Where the numbers come from: Google's own figures for advertisers.")
    refute has_element?(view, "#answer-sources", "$")
    assert has_element?(view, "#answer-sources-phrases", "All 2 searches")

    assert has_element?(
             # Views and the Niche in the URL
             view,
             ~s(#answer-sources-rejected[href="/app/runs/#{run.id}/results?view=rejected"]),
             "1 search I left out, and why"
           )

    view |> element("#answer-sources-rejected") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?view=rejected")
    assert has_element?(view, "#left-out-reason-0", "poza ofertą testową")
    view |> element("#left-out-reason-0-toggle") |> render_click()
    assert has_element?(view, "#rejected-phrases-#{rejected.id}")
  end

  test "every part of the answer view stacks on a phone and the searches table scrolls in its own box", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    start = go_niche(run, cut_off(:skip_below) + 10, %{})
    go_niche(run, cut_off(:skip_below), %{})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#results-views.flex-wrap")
    assert has_element?(view, "#answer-facts.grid")
    assert has_element?(view, "#start-here #niche-facts.grid")
    assert has_element?(view, "#start-here div.overflow-x-auto > table")
    assert has_element?(view, "#runners-up > div.grid")
    assert has_element?(view, "#skip-list ul.flex-col")
    assert has_element?(view, "#answer-sources.flex-wrap")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: start.id]}")

    assert has_element?(view, "#niche-detail div.overflow-x-auto > table")
  end

  test "the description stays in full in the status row, whatever its length", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    # The topics view

    description =
      "An online tool that checks whether people look for a business idea before you build it. For founders and small business owners."

    run = awaiting_choice_run(scope, %{description: description, city: "Płock"})

    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert element_text(view, "#app-status #run-description") == description
    assert has_element?(view, "#app-status #run-market", "Płock, Poland · Polish")
    refute has_element?(view, "#run-description-toggle")
  end

  test "an unknown view and the old Niches view open the answer", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})

    for view_param <- ["niches", "cokolwiek"] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[view: view_param]}")

      assert has_element?(view, "#view-answer[aria-current=page]")
      assert has_element?(view, "#start-here")
    end
  end

  test "a Niche id that is unknown, malformed, rejected or another run's shows the view and changes nothing", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    start = go_niche(run, cut_off(:skip_below), %{})
    rejected = niche_with_search(run: run, status: :rejected, name: "Nisza odrzucona testowa")
    foreign = niche_with_search(run: awaiting_choice_run(scope), name: "Nisza z innego researchu")
    deleted = niche_with_search(run: run)
    Repo.delete!(deleted)

    for niche_param <- [deleted.id, "nie-liczba", rejected.id, foreign.id] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche_param]}")

      assert has_element?(view, "#start-here[data-niche-id='#{start.id}']")
      refute has_element?(view, "#niche-detail")
      refute has_element?(view, "#results", "Nisza odrzucona testowa")
      refute has_element?(view, "#results", "Nisza z innego researchu")
    end

    assert Repo.get!(Niche, rejected.id).status == :rejected
    assert Repo.get!(Niche, foreign.id).status == :proposed
  end

  test "each results view says once, where it first names Google's first page, that it is the first 10 results Google shows",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below) + 40, %{})

    for {path, first_mention} <- [
          {~p"/app/runs/#{run}/results", "#answer-fact-first_page"},
          {~p"/app/runs/#{run}/results?view=topics", "#niches-go-count"},
          {~p"/app/runs/#{run}/results?#{[niche: niche.id]}", "#niche-verdict"}
        ] do
      {:ok, view, _html} = live(conn, path)
      text = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#results") |> LazyHTML.text()

      assert has_element?(view, first_mention, "the first 10 results it shows")
      assert text |> String.split("the first 10 results it shows") |> length() == 2
    end
  end

  test "a Skip page opened on its own explains Google's first page at its first mention, once", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below) + 40, %{})
    unchecked = niche_with_search(run: run, name: "Skip without a checked first page")
    checked = insert(:niche, run: run, name: "Skip with a checked first page")
    phrase = phrase_in_niche(run, checked, %{volume: 3, cpc: nil})
    insert(:serp_assessment, run: run, phrase: phrase.phrase, labels: labels(%{"blog" => 6, "forum" => 4}))

    for {niche, first_mention} <- [{unchecked, "#niche-fact-first-page"}, {checked, "#niche-evidence-first-pages"}] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
      text = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#results") |> LazyHTML.text()

      refute has_element?(view, "#niche-verdict", "first page")
      assert has_element?(view, first_mention, "Google's first page (the first 10 results it shows)")
      assert text |> String.split("the first 10 results it shows") |> length() == 2
    end
  end

  test "a Skip page opened on its own where Google showed no results explains Google's first page on its fact, once",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below) + 40, %{})
    empty = insert(:niche, run: run, name: "Skip with an empty first page")
    phrase = phrase_in_niche(run, empty, %{volume: 3, cpc: nil})
    snapshot = insert(:serp_snapshot, phrase: phrase.phrase, location_code: run.location_code, results: [])
    insert(:serp_assessment, run: run, phrase: phrase.phrase, serp_snapshot: snapshot, labels: [])

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: empty.id]}")
    text = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#results") |> LazyHTML.text()

    refute has_element?(view, "#niche-verdict", "first page")

    assert has_element?(
             view,
             "#niche-fact-first-page",
             "on Google's first page (the first 10 results it shows) for these searches"
           )

    assert text |> String.split("the first 10 results it shows") |> length() == 2
  end

  test "a page's searches come in two groups: the ones whose first 10 results I read, with how much they cover, and the rest",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 600, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    rest = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    Enum.each([first, second], &insert(:serp_assessment, run: run, phrase: &1.phrase, labels: labels(%{"blog" => 10})))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#niche-phrases-checked-note",
             "I read the first 10 results Google shows for the 2 searches people type most. Together they make up 90% of how often people search for this."
           )

    assert has_element?(view, "#niche-phrases #niche-phrases-#{first.id}", "guides and blogs")
    assert has_element?(view, "#niche-phrases-other-heading", "Typed less often")
    assert has_element?(view, "#niche-other-phrases #niche-phrases-#{rest.id}", "no ads")
    refute has_element?(view, "#niche-other-phrases-volumes ~ th", "Who is on Google's first page")
    refute render(view) =~ "—"
  end

  test "with only the most typed search read, its share is said in the singular", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 900, cpc: nil})
    phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"blog" => 10}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#niche-phrases-checked-note",
             "I read the first 10 results Google shows for the search people type most. That's 90% of how often people search for this."
           )
  end

  test "when every search was read there is one group and no share", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrases = Enum.map([400, 200], &phrase_in_niche(run, niche, %{volume: &1, cpc: nil}))
    Enum.each(phrases, &insert(:serp_assessment, run: run, phrase: &1.phrase, labels: labels(%{"blog" => 10})))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#niche-phrases-checked-note",
             "I read the first 10 results Google shows for each of these searches."
           )

    refute has_element?(view, "#niche-phrases-checked-note", "%")
    refute has_element?(view, "#niche-phrases-other-heading")
    refute has_element?(view, "#niche-other-phrases")
  end

  test "a page with one search, read, says so for this search", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    only = phrase_in_niche(run, niche, %{volume: 400, cpc: nil})
    insert(:serp_assessment, run: run, phrase: only.phrase, labels: labels(%{"blog" => 10}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-phrases-checked-note", "I read the first 10 results Google shows for this search.")
  end

  test "when no search was read the table has no first-page column, no note and no second heading", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: 400, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-other-phrases #niche-phrases-#{phrase.id}")
    refute has_element?(view, "#niche-phrases-checked-note")
    refute has_element?(view, "#niche-phrases-other-heading")
    refute has_element?(view, "#niche-evidence-phrases th", "Who is on Google's first page")
  end

  test "a search whose first 10 results were read but Google showed none says so", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: 400, cpc: nil})
    snapshot = insert(:serp_snapshot, phrase: phrase.phrase, location_code: run.location_code, results: [])
    insert(:serp_assessment, run: run, phrase: phrase.phrase, serp_snapshot: snapshot, labels: [])

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-phrases #niche-phrases-#{phrase.id}", "Google showed no results")
  end

  test "the topics view lists the Niches on offer under Go, Harder and Skip with their counts, in rank order",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    harder = harder_niche(run, skip_below + 7, nil)
    second_go = go_niche(run, skip_below + 20, %{})
    first_go = go_niche(run, skip_below + 1_134, %{name: "Nisza pierwsza testowa"})
    low = insert(:niche, run: run, name: "Nisza mało szukana testowa")
    phrase_in_niche(run, low, %{volume: skip_below - 1, cpc: nil})
    rejected = insert(:niche, run: run, status: :rejected, name: "Nisza odrzucona testowa")
    phrase_in_niche(run, rejected, %{volume: skip_below + 5_000, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    view |> element("#view-niches", "What people look for") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?view=topics")
    assert has_element?(view, "#view-niches[aria-current=page]")

    assert has_element?(view, "#results > h1#results-headline.sr-only", "What people look for")

    assert view |> element_text("#niches-view #niches-go-count") |> String.trim() ==
             "2 of the 4 are easy to get onto Google's first page, the first 10 results it shows."

    refute has_element?(view, "#niches-view", "Yes, people search for this, but not many.")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("h1") |> Enum.count() == 1
    assert has_element?(view, "#view-niches[aria-current=page]", "What people look for")
    refute has_element?(view, "#niches-view", "What people look for")

    assert has_element?(
             view,
             "#results-explainer",
             "Each row is one thing people look for, with all the ways they type it put together."
           )

    assert has_element?(view, "#niches-legend-direct", "Businesses like yours (hard to beat)")

    assert has_element?(
             view,
             "#niches-legend-weak",
             "Guides, blogs, forums and business directories (a business's page usually beats them)"
           )

    assert has_element?(view, "#niches-legend-other", "Big portals, such as Yelp or Reddit (hard to beat)")

    assert has_element?(
             view,
             "#niches-view > section:nth-of-type(1)#niches-go h2.text-app-good",
             "Go for these · 2"
           )

    assert has_element?(
             view,
             "#niches-view > section:nth-of-type(2)#niches-harder h2.text-app-warn",
             "Harder to get onto Google's first page · 1"
           )

    assert has_element?(
             view,
             "#niches-view > section:nth-of-type(3)#niches-skip h2",
             "Skip: almost nobody searches · 1"
           )

    assert has_element?(view, "#niches-go li:nth-child(1)#niche-row-#{first_go.id}", "Nisza pierwsza testowa")
    assert has_element?(view, "#niches-go li:nth-child(2)#niche-row-#{second_go.id}")
    assert has_element?(view, "#niches-harder li:nth-child(1)#niche-row-#{harder.id}")
    assert has_element?(view, "#niches-skip li:nth-child(1)#niche-row-#{low.id}", "Nisza mało szukana testowa")
    assert has_element?(view, "#niche-row-#{first_go.id} [data-part=advice].text-app-good", "Best chance")
    assert has_element?(view, "#niche-row-#{second_go.id} [data-part=advice].text-app-good", "Good chance")
    refute has_element?(view, "#niche-row-#{harder.id} [data-part=advice]")
    refute has_element?(view, "#niche-row-#{low.id} [data-part=advice]")
    refute has_element?(view, "#niche-row-#{rejected.id}")
    refute has_element?(view, "#results", "Nisza odrzucona testowa")

    for niche <- [first_go, second_go, harder, low] do
      assert has_element?(
               view,
               ~s(a#niche-row-#{niche.id}-open[href="/app/runs/#{run.id}/results?niche=#{niche.id}&view=topics"])
             )
    end

    view |> element("#niche-row-#{first_go.id}-open", "Open") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?niche=#{first_go.id}&view=topics")
    assert has_element?(view, "#niche-detail h1", "Nisza pierwsza testowa")

    assert has_element?(
             view,
             ~s(#niche-breadcrumb-parent[href="/app/runs/#{run.id}/results?view=topics"]),
             "What people look for"
           )
  end

  test "with only Harder and Skip topics the headline says none is easy to get onto Google's first page, above the best chance",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    skip_below = cut_off(:skip_below)
    first = harder_niche(run, skip_below + 40, labels(%{"direct_competitor" => 6, "blog" => 4}))
    harder_niche(run, skip_below, nil)
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(
             view,
             "#niches-view #niches-go-count",
             "None of the 3 is easy to get onto Google's first page, the first 10 results it shows."
           )

    refute has_element?(view, "#niches-go")

    assert has_element?(
             view,
             "#my-pick[data-niche-id='#{first.id}'] #my-pick-name",
             "Your best chance, though not an easy one: #{first.name}"
           )

    refute has_element?(view, "#my-pick button, #my-pick a")
  end

  test "when every one is a Skip the headline says almost nobody searches, not who holds the first page",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {total, sentence} <- [
          {1, "Almost nobody searches for it."},
          {4, "Almost nobody searches for any of the 4."}
        ] do
      run = awaiting_choice_run(scope)
      Enum.each(1..total, fn _number -> niche_with_search(run: run) end)

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

      assert view |> element_text("#niches-go-count") |> String.trim() == sentence
    end
  end

  test "a single topic that isn't Go says it isn't easy to get onto Google's first page", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    harder_niche(run, cut_off(:skip_below), nil)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(
             view,
             "#niches-go-count",
             "It isn't easy to get onto Google's first page, the first 10 results it shows."
           )
  end

  test "one Go topic of three makes the headline say 1 of the 3 is easy", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    harder_niche(run, cut_off(:skip_below), nil)
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(
             view,
             "#niches-go-count",
             "1 of the 3 is easy to get onto Google's first page, the first 10 results it shows."
           )
  end

  test "the list view's opening sentence agrees for none, one or some of four, and for a single one", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    explained = "easy to get onto Google's first page, the first 10 results it shows."

    for {go, total, sentence} <- [
          {0, 4, "None of the 4 is " <> explained},
          {1, 4, "1 of the 4 is " <> explained},
          {2, 4, "2 of the 4 are " <> explained},
          {0, 1, "It isn't " <> explained},
          {1, 1, "It is " <> explained}
        ] do
      run = awaiting_choice_run(scope)
      Enum.each(1..go//1, fn _number -> go_niche(run, cut_off(:skip_below), %{}) end)
      Enum.each(1..(total - go)//1, fn _number -> harder_niche(run, cut_off(:skip_below), nil) end)

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

      assert view |> element_text("#niches-go-count") |> String.trim() == sentence
    end
  end

  test "a Harder row whose first page wasn't checked leaves its advice label out, a checked one keeps it",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    unchecked = harder_niche(run, cut_off(:skip_below), nil)
    checked = harder_niche(run, cut_off(:skip_below), labels(%{"direct_competitor" => 2, "blog" => 5, "portal" => 3}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    refute has_element?(view, "#niche-row-#{unchecked.id} [data-part=advice]")
    assert has_element?(view, "#niche-row-#{unchecked.id}-unchecked", "First page not checked")
    assert has_element?(view, "#niche-row-#{checked.id} [data-part=advice]")
  end

  test "a Recommendation no Niche has is left out of the topics view", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niches-go")
    assert has_element?(view, "#niches-skip")
    refute has_element?(view, "#niches-harder")
  end

  test "a Skip row opens its detail too", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    low = niche_with_search(run: run, name: "Nisza do pominięcia testowa")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")
    view |> element("#niche-row-#{low.id}-open") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?niche=#{low.id}&view=topics")
    assert has_element?(view, "#niche-detail h1", "Nisza do pominięcia testowa")
  end

  test "each row's Demand bar is scaled to the highest Demand listed", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    below = cut_off(:skip_below) - 1
    highest = go_niche(run, below * 4, %{})
    half = go_niche(run, below * 2, %{})
    low = insert(:niche, run: run)
    phrase_in_niche(run, low, %{volume: below, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{highest.id} [data-part=demand]", Format.integer(below * 4))
    assert has_element?(view, ~s(#niche-row-#{highest.id} [data-part=demand-bar].bg-on-app[style="width: 100%"]))
    assert has_element?(view, ~s(#niche-row-#{half.id} [data-part=demand-bar][style="width: 50%"]))
    assert has_element?(view, "#niches-skip #niche-row-#{low.id} [data-part=demand]", Format.integer(below))
    assert has_element?(view, ~s(#niche-row-#{low.id} [data-part=demand-bar].bg-on-app-muted[style="width: 25%"]))
  end

  test "a row's Demand of one is typed 1 time a month", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 1, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id} [data-part=demand]", "1 time a month")
    refute has_element?(view, "#niche-row-#{niche.id} [data-part=demand]", "times")
  end

  test "Demand bars are empty when no Niche listed has any Demand", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id} [data-part=demand]", "0")
    assert has_element?(view, ~s(#niche-row-#{niche.id} [data-part=demand-bar][style="width: 0%"]))
  end

  test "the first-page bar shows who holds the first pages in three parts, with its sentence and an accessible name",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = harder_niche(run, cut_off(:skip_below), labels(%{"direct_competitor" => 2, "blog" => 5, "portal" => 3}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    first_page = "#niche-row-#{niche.id}-first-page[role=img]"

    assert has_element?(
             view,
             ~s(#{first_page}[aria-label="Of 10 results on Google's first pages: 2 businesses like yours, 5 guides, blogs, forums or business directories, 3 big portals"])
           )

    assert has_element?(view, ~s(#{first_page} [data-part=direct].bg-on-app[style="width: 20%"]))
    assert has_element?(view, ~s(#{first_page} [data-part=weak].bg-accent[style="width: 50%"]))
    assert has_element?(view, ~s(#{first_page} [data-part=other].bg-app-line-strong[style="width: 30%"]))
    assert has_element?(view, "#niche-row-#{niche.id}-first-page-note", "2 of 10 results are businesses like yours")
    refute has_element?(view, "#niche-row-#{niche.id}-unchecked")
  end

  test "first-page parts that don't divide evenly still fill the bar exactly, and one of each is said in the singular",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = harder_niche(run, cut_off(:skip_below), labels(%{"direct_competitor" => 1, "forum" => 1, "portal" => 1}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    first_page = "#niche-row-#{niche.id}-first-page"

    assert has_element?(
             view,
             ~s(#{first_page}[aria-label="Of 3 results on Google's first pages: 1 business like yours, 1 guide, blog, forum or business directory, 1 big portal"])
           )

    assert has_element?(view, ~s(#{first_page} [data-part=direct][style="width: 33%"]))
    assert has_element?(view, ~s(#{first_page} [data-part=weak][style="width: 34%"]))
    assert has_element?(view, ~s(#{first_page} [data-part=other][style="width: 33%"]))
    assert has_element?(view, "#niche-row-#{niche.id}-first-page-note", "1 of 3 results is a business like yours")
  end

  test "a row whose first page wasn't checked says so in place of the bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = harder_niche(run, cut_off(:skip_below), nil)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id}-unchecked", "First page not checked")
    refute has_element?(view, "#niche-row-#{niche.id}-first-page")
  end

  test "a checked first page with no results says Google showed none", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = harder_niche(run, cut_off(:skip_below), [])

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id}-no-results", "Google showed no results")
    refute has_element?(view, "#niche-row-#{niche.id}-first-page")
  end

  test "a Skip row says too few searches in place of an unchecked bar, and shows the bar when it was checked",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    below = cut_off(:skip_below) - 1
    unchecked = harder_niche(run, below, nil)
    checked = harder_niche(run, below, labels(%{"blog" => 4}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niches-skip #niche-row-#{unchecked.id}-unchecked", "Too few searches")
    refute has_element?(view, "#niche-row-#{unchecked.id}-first-page")
    assert has_element?(view, ~s(#niches-skip #niche-row-#{checked.id}-first-page [data-part=weak][style="width: 100%"]))
    assert has_element?(view, "#niche-row-#{checked.id}-first-page-note", "0 of 4 results are businesses like yours")
    refute has_element?(view, "#niche-row-#{checked.id}-site-page")
  end

  test "the topics view names Start Here as your best chance with why, as a plain statement with no button or page plan",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    demand = cut_off(:skip_below) + 30
    start = go_niche(run, demand, %{name: "Nisza wybrana testowa"})
    go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(
             view,
             "#my-pick[data-niche-id='#{start.id}'] #my-pick-name",
             "Your best chance: Nisza wybrana testowa"
           )

    refute has_element?(view, "#my-pick-name", "though not an easy one")

    assert has_element?(
             view,
             "#my-pick-reasons",
             "People type these searches into Google about #{Format.integer(demand)} times a month. " <>
               "Of the 10 results I checked on Google's first pages for these searches"
           )

    refute has_element?(view, "#my-pick button, #my-pick a")
    refute element_text(view, "#niches-view") =~ ~r/page plans?|\bbriefs?\b|choose/i
    assert lime_buttons(view) == 0
  end

  test "the best chance stays a plain statement when Start Here has a stored page or the run is stopped", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    with_page = awaiting_choice_run(scope)
    niche = go_niche(with_page, cut_off(:skip_below), %{status: :chosen})
    insert(:page, run: with_page, niche: niche, status: :ready, brief: build(:brief))
    stopped = awaiting_choice_run(scope, %{status: :stopped})
    go_niche(stopped, cut_off(:skip_below), %{})

    for run <- [with_page, stopped] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

      assert has_element?(view, "#my-pick #my-pick-reasons")
      refute has_element?(view, "#my-pick button, #my-pick a")
      refute has_element?(view, "a[href^='/app/pages']")
      refute has_element?(view, "#my-pick", "Resume")
    end
  end

  test "without a Start Here the topics view names no best chance and a choice sent anyway changes nothing", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    low = niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{low.id}")
    refute has_element?(view, "#my-pick")
    assert lime_buttons(view) == 0

    render_hook(view, "choose", %{})

    assert Repo.get!(Niche, low.id).status == :proposed
    assert Repo.get_by(Page, cluster_id: low.id) == nil
  end

  test "the topics view says when no topic is left", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche_with_search(run: run, status: :rejected)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#results-headline.sr-only", "What people look for")
    refute has_element?(view, "#niches-go-count")
    assert has_element?(view, "#niches-empty", "Nothing is left to choose from.")
    refute has_element?(view, "#niches-legend")
    refute has_element?(view, "#results-explainer")
    refute has_element?(view, "#my-pick")
  end

  test "on a phone each topic row stacks its cells and every link is a full-size target", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id}.flex-col")
    assert has_element?(view, "#niches-go [aria-hidden=true].max-sm\\:hidden", "Typed a month")

    assert has_element?(
             view,
             "#niche-row-#{niche.id} [data-part=demand]",
             "#{Format.integer(cut_off(:skip_below))} times a month"
           )

    assert has_element?(view, "#niche-row-#{niche.id} [data-part=demand] .sm\\:sr-only", "times a month")
    assert has_element?(view, "#niche-row-#{niche.id} [aria-hidden=true] [data-part=demand-bar]")
    assert has_element?(view, "#niches-legend.flex-wrap")
    assert has_element?(view, "#niche-row-#{niche.id}-open.min-h-target-min")
    assert has_element?(view, "#my-pick.min-w-0.flex-col")
    assert has_element?(view, "#my-pick-name.break-words")
    refute has_element?(view, "#niches-view .overflow-x-auto")
  end

  test "\"All searches\" lists the kept Phrases with their Niche, Volume and CPC", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run, name: "Nisza widoku fraz")
    kept = phrase_in_niche(run, niche, %{volume: 4_321, cpc: "0.65"})
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    view |> element("#view-phrases") |> render_click()

    assert_patch(view, "/app/runs/#{run.id}/results?view=phrases")
    assert has_element?(view, "#results > h1#results-headline.sr-only", "What they type")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("h1") |> Enum.count() == 1

    assert view |> element_text("#results-explainer") |> String.trim() ==
             "What people type into Google, how many times a month, and the ad click price."

    assert visible_label_count(view, "What they type") == 1
    assert has_element?(view, "#view-phrases[aria-current=page] [data-part=count]", "1")
    assert has_element?(view, "#view-rejected [data-part=count]", "1")
    assert has_element?(view, "#view-niches [data-part=count]", "1")
    assert has_element?(view, "#phrases-#{kept.id}", kept.phrase.phrase)
    assert has_element?(view, "#phrases-#{kept.id}", "Part of “Nisza widoku fraz”")
    assert has_element?(view, "#phrases-#{kept.id}", "typed 4,321 times a month · ad click price: $0.65")
    refute has_element?(view, "#phrases-#{rejected.id}")
    refute has_element?(view, "#answer")
  end

  test "\"Searches I left out\" lists the Rejected Phrases with their reasons", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche_with_search(run: run)
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=rejected")

    assert has_element?(view, "#view-rejected[aria-current=page]", "Searches I left out")
    assert has_element?(view, "#view-rejected [data-part=count].bg-accent.text-ink", "1")
    refute has_element?(view, "#view-phrases [data-part=count].bg-accent")
    assert has_element?(view, "#results > h1#results-headline.sr-only", "Searches I left out")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("h1") |> Enum.count() == 1
    refute has_element?(view, "#results-explainer")
    refute render(view) =~ "Each with the reason I didn&#39;t use it."
    refute render(view) =~ "Each with the reason I didn't use it."
    assert visible_label_count(view, "Searches I left out") == 1
    assert has_element?(view, "#left-out-reason-0-toggle[aria-expanded=false]", "poza ofertą testową")
    refute has_element?(view, "#rejected-phrases-#{rejected.id}")

    view |> element("#left-out-reason-0-toggle") |> render_click()

    assert has_element?(view, "#left-out-reason-0-toggle[aria-expanded=true]")
    assert has_element?(view, "#left-out-reason-0-searches #rejected-phrases-#{rejected.id}", rejected.phrase.phrase)

    view |> element("#left-out-reason-0-toggle") |> render_click()

    refute has_element?(view, "#rejected-phrases-#{rejected.id}")
  end

  test "\"Searches I left out\" counts and lists only searches I read and left out, one row per reason, the largest first",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche_with_search(run: run)

    named =
      Enum.map(1..3, fn _number ->
        insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
      end)

    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Another country.")
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Google can't count searches with a symbol like ™")

    hidden =
      Enum.map(
        [Rejection.beyond_limit(), Rejection.spelling_variant("kawa"), Rejection.close_variant("kawa")],
        &insert(:run_phrase, run: run, status: :rejected, rejection_reason: &1)
      )

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}/results?view=rejected")

    assert has_element?(view, "#view-rejected [data-part=count]", "5")
    assert has_element?(view, "#left-out-reason-0", "Looks for a named roastery.")
    assert has_element?(view, "#left-out-reason-0 [data-part=count]", "3")
    assert has_element?(view, "#left-out-reason-1 [data-part=count]", "1")
    assert has_element?(view, "#left-out-reason-2 [data-part=count]", "1")
    assert has_element?(view, "#left-out-reasons", "Google can't count these searches")
    refute has_element?(view, "#left-out-reason-3")
    # The Niche's detail
    refute html =~ "beyond the number of searches"

    view |> element("#left-out-reason-0-toggle") |> render_click()

    for run_phrase <- named, do: assert(has_element?(view, "#rejected-phrases-#{run_phrase.id}"))
    for run_phrase <- hidden, do: refute(has_element?(view, "#rejected-phrases-#{run_phrase.id}"))
  end

  test "\"Searches I left out\" with nothing left out says so", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche_with_search(run: run)
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: Rejection.beyond_limit())

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=rejected")

    assert has_element?(view, "#view-rejected [data-part=count]", "0")
    assert has_element?(view, "#left-out-empty", "I left no search out.")
  end

  test "a topic whose only search was left out because its first page couldn't be read disappears, the search is listed with that reason",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    kept = go_niche(run, cut_off(:skip_below), %{})
    emptied = insert(:niche, run: run)

    left_out =
      insert(:run_phrase,
        run: run,
        status: :rejected,
        rejection_reason: "I couldn't read the first 10 results Google shows for this search"
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{kept.id}")
    refute has_element?(view, "#niche-row-#{emptied.id}")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=rejected")
    view |> element("#left-out-reason-0-toggle") |> render_click()

    assert has_element?(view, "#rejected-phrases-#{left_out.id}", left_out.phrase.phrase)
    assert has_element?(view, "#left-out-reason-0", "I couldn't read the first 10 results Google shows for this search")
  end

  test "more kept Phrases than the list shows say how many are shown", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    insert_list(501, :run_phrase, run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=phrases")

    assert has_element?(view, "#results", "Showing the first 500 of 501.")
  end

  test "a kept Phrase without a Volume says its Volume is too few to measure and it has no ads", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    unmeasured = insert(:run_phrase, run: run)
    measured_without_volume = insert(:run_phrase, run: run)

    insert(:metrics,
      phrase: measured_without_volume.phrase,
      location_code: run.location_code,
      search_volume: nil,
      cpc: nil
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=phrases")

    assert has_element?(view, "#phrases-#{unmeasured.id}", "too few searches to measure · ad click price: no ads")

    assert has_element?(
             view,
             "#phrases-#{measured_without_volume.id}",
             "too few searches to measure · ad click price: no ads"
           )
  end

  test "the opened Niche shows its decision card, then the evidence in three closed rows, then the quiet link to remove it",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{city: "Płock", city_location_code: 9_990_777})
    niche = insert(:niche, run: run, name: "Czartery testowe", reading: "Pierwsze zdanie testowe. Drugie zdanie testowe.")
    city_demand = cut_off(:city_skip_below) + 3
    checked = phrase_in_niche(run, niche, %{volume: 2_345, cpc: "0.40"})

    insert(:metrics,
      phrase: checked.phrase,
      location_code: 9_990_777,
      search_volume: city_demand,
      cpc: Decimal.new("0.75")
    )

    unchecked = phrase_in_niche(run, niche, %{volume: 655, cpc: "1.20"})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"blog" => 5, "directory" => 5}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#results > #results-views:first-child ~ #niche-detail")
    assert has_element?(view, "#niche-detail > #niche-breadcrumb + #niche-decision + #niche-evidence:last-child")
    refute has_element?(view, "#results", "out of 10")
    assert has_element?(view, "#niche-decision[data-kind=go] #niche-label.text-app-good", "Best chance")
    assert has_element?(view, "#niche-decision h1", "Czartery testowe")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("h1") |> Enum.count() == 1

    assert has_element?(
             view,
             "#niche-verdict",
             "People in Płock search for this about #{city_demand} times a month, and most of Google's first page (the first 10 results it shows) is " <>
               "guides, blogs, forums and business directories, not businesses like yours. A good page can get onto it."
           )

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page", "niche-fact-cpc"]
    assert has_element?(view, "#niche-fact-demand [data-part=value]", "#{city_demand} times a month")
    assert has_element?(view, "#niche-fact-demand [data-part=note]", "people search for this in Płock")
    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "0 of 10 results")
    assert has_element?(view, "#niche-fact-first-page [data-part=note]", "on Google are businesses like yours")
    assert has_element?(view, "#niche-fact-cpc [data-part=value]", "$0.75")
    assert has_element?(view, "#niche-fact-cpc [data-part=note]", "is what businesses pay Google for one ad click")
    assert has_element?(view, "#niche-decision > #niche-facts:last-child")
    refute has_element?(view, "#niche-decision button, #niche-decision a")
    refute has_element?(view, "#niche-next-step")
    assert lime_buttons(view) == 0

    assert has_element?(view, "#niche-evidence h2", "Why I say that")

    for {row, title, count} <- [
          {"phrases", "What people type into Google", "2 searches"},
          {"first-pages", "Who is on Google's first page today", "10 results"},
          {"prices", "What competitors charge", "nobody to check"}
        ] do
      assert has_element?(view, "#niche-evidence-#{row}:not([open]) > summary", title)
      assert has_element?(view, "#niche-evidence-#{row} > summary [data-part=count]", count)

      assert has_element?(
               view,
               "#niche-evidence-#{row} > summary .hero-chevron-down-mini.group-open\\/evidence\\:rotate-180"
             )
    end

    assert has_element?(view, "#niche-evidence-phrases #niche-reading", "Pierwsze zdanie testowe. Drugie zdanie testowe.")
    refute has_element?(view, "#reject-niche")
    refute element_text(view, "#niche-detail") =~ "isn't for me"
    assert has_element?(view, "#niche-phrases-volumes[colspan='2']", "How many times a month people type it")
    assert has_element?(view, "#niche-phrases-country", "Poland")
    assert has_element?(view, "#niche-detail th", "Search")
    assert has_element?(view, "#niche-detail th", "Ad click price")
    assert has_element?(view, "#niche-detail th", "Who is on Google's first page")
    assert has_element?(view, "#niche-phrases-city", "Płock")
    assert has_element?(view, "#page-type-direct_competitor dt", "businesses like yours")
    assert has_element?(view, "#page-type-directory dd", "Business listings and comparison sites.")
    assert has_element?(view, "#page-type-blog [data-part=site] a", "wynik-1.example")
    assert has_element?(view, "#page-type-directory [data-part=site]", "wynik-6.example")
    refute has_element?(view, "#page-type-forum [data-part=sites]")
    assert has_element?(view, "#niche-phrases-#{checked.id}", checked.phrase.phrase)
    assert has_element?(view, "#niche-phrases-#{checked.id}", "2,345")
    assert has_element?(view, "#niche-phrases-#{checked.id}", "#{city_demand}")
    assert has_element?(view, "#niche-phrases-#{checked.id}", "$0.40")
    assert has_element?(view, "#niche-phrases-#{checked.id}", "guides and blogs, business directories")

    assert has_element?(
             view,
             "#niche-phrases-#{checked.id} [data-part=sites]",
             "wynik-1.example, wynik-2.example, wynik-3.example"
           )

    assert has_element?(
             view,
             "#niche-phrases-#{checked.id} a[data-part=more-sites][href='#first-page-#{checked.id}'][phx-click=open_first_page]",
             "and 7 more"
           )

    refute has_element?(view, "#niche-phrases-#{unchecked.id} [data-part=sites]")
    assert has_element?(view, "#niche-other-phrases #niche-phrases-#{unchecked.id}")
  end

  test "near-identical searches count once in the Demand but are all in the table of searches", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    twin_volume = cut_off(:skip_below) + 70
    first_twin = phrase_in_niche(run, niche, %{volume: twin_volume, cpc: "0.90"})
    second_twin = phrase_in_niche(run, niche, %{volume: twin_volume, cpc: "0.90"})
    other = phrase_in_niche(run, niche, %{volume: 15, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-fact-demand [data-part=value]", "#{Format.integer(twin_volume + 15)} times a month")

    for phrase <- [first_twin, second_twin, other] do
      assert has_element?(view, "#niche-phrases-#{phrase.id}", phrase.phrase.phrase)
    end
  end

  test "a Harder Niche against strong competition is marked as hard to get into, in the warning colour", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    demand = cut_off(:skip_below)
    niche = harder_niche(run, demand, labels(%{"direct_competitor" => 7, "portal" => 3}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{niche.id} [data-part=advice].text-app-warn", "Hard to get in")

    assert has_element?(
             view,
             "#niches-harder #niche-row-#{niche.id}-first-page-note",
             "7 of 10 results are businesses like yours"
           )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-decision[data-kind=harder] #niche-label.text-app-warn", "Hard to get in")

    assert has_element?(
             view,
             "#niche-verdict",
             "People in Poland search for this about #{Format.integer(demand)} times a month, " <>
               "but 7 of the 10 results on Google's first page (the first 10 results it shows) are businesses like yours. Getting onto it will be hard and slow."
           )

    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "7 of 10 results")
    assert has_element?(view, "#niche-fact-first-page [data-part=note]", "on Google are businesses like yours")
    assert has_element?(view, "#niche-evidence-first-pages [data-part=count]", "10 results")
    assert has_element?(view, "#niche-first-page[role=img]")
    assert has_element?(view, "#niche-first-page-note", "7 of 10 results are businesses like yours")
    assert has_element?(view, "#niche-first-page-legend-direct", "Businesses like yours (hard to beat)")
  end

  test "the answer says what it can't tell, and the niche page shows Google's map for the searches that have one",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    with_map = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 50, cpc: nil})
    without_map = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 10, cpc: nil})

    map_items = [
      %{"type" => "local_pack", "title" => "Serwis Testowy A", "rating" => %{"value" => 4.4, "votes_count" => 730}},
      %{"type" => "local_pack", "title" => "Serwis Testowy B", "rating" => nil}
    ]

    insert(:serp_assessment,
      run: run,
      phrase: with_map.phrase,
      serp_snapshot:
        build(:serp_snapshot, phrase: with_map.phrase, raw: %{"tasks" => [%{"result" => [%{"items" => map_items}]}]}),
      labels: labels(%{"blog" => 10})
    )

    insert(:serp_assessment, run: run, phrase: without_map.phrase, labels: labels(%{"blog" => 10}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#answer #answer-notes #answer-note-map", "For 1 of the 2 searches I checked")
    assert has_element?(view, "#answer-note-limits", "What this can't tell you")
    assert has_element?(view, "#answer-note-limits a[href='/guides/how-to-test-a-business-idea']")
    refute has_element?(view, "#answer-note-other_ways")
    refute has_element?(view, "#answer-note-city_without_figures")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-map-note", "For 1 of the 2 searches I checked, Google also shows a map")

    assert has_element?(
             view,
             "#first-page-#{with_map.id} [data-part=first-page-map] [data-part=map-business]",
             "Serwis Testowy A"
           )

    assert has_element?(view, "#first-page-#{with_map.id} [data-part=map-business]", "rated 4.4 · 730 reviews")
    assert has_element?(view, "#first-page-#{with_map.id} [data-part=map-business]", "Serwis Testowy B")
    refute has_element?(view, "#first-page-#{without_map.id} [data-part=first-page-map]")
  end

  test "a niche page whose first pages show no map says nothing about one", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-competitors")
    refute has_element?(view, "#niche-map-note")
  end

  test "a city run Google has no city figures for is judged on the country and says so, with other ways to test the idea",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{city: "Płock", city_location_code: 9_990_781})
    counted = niche_with_search(run: run)
    run_phrase = Repo.get_by!(RunPhrase, run_id: run.id, cluster_id: counted.id)

    insert(:metrics,
      phrase: nil,
      keyword_id: run_phrase.keyword_id,
      location_code: run.city_location_code,
      search_volume: 0,
      cpc: nil
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#results-headline", "Google shows almost no searches for this.")
    assert has_element?(view, "#answer-note-city_without_figures", "Google has no figures for Płock")
    assert has_element?(view, "#answer-note-other_ways", "Few searches don't prove the idea is bad.")

    assert has_element?(
             view,
             "#answer-note-other_ways a[href='/guides/how-to-test-a-business-idea']",
             "How to test a business idea"
           )

    refute has_element?(view, "#answer-note-limits")
  end

  test "a Niche nobody searches for is marked as one not to spend time on", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niches-skip #niche-row-#{niche.id}-unchecked", "Too few searches")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-evidence-phrases [data-part=count]", "1 search")

    assert has_element?(
             view,
             "#niche-decision[data-kind=skip] #niche-label.text-on-app-muted",
             "Don't spend time on this"
           )

    assert has_element?(
             view,
             "#niche-verdict",
             "Google's figures show no searches for this in Poland: fewer than it can measure in a month. " <>
               "A page about it would bring almost no visitors, so I'd skip it."
           )

    assert has_element?(view, "#niche-fact-demand [data-part=value]", "0 times a month")
    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "Not checked")
    refute has_element?(view, "#niche-decision button")
    refute has_element?(view, "#reject-niche")
  end

  test "each checked Phrase lists the sites on Google's first page with their type, each closed", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 900, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 500, cpc: nil})
    empty = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    unchecked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})

    results = [
      %{
        "position" => 1,
        "url" => "https://lodowisko-testowe.example/wypozyczalnia",
        "domain" => "lodowisko-testowe.example",
        "title" => "Wypożyczalnia testowa"
      },
      %{"position" => 2, "url" => "javascript:alert(1)", "domain" => "dziwny-adres.example", "title" => nil},
      %{"position" => 3, "url" => "http://bez-typu.example/", "domain" => "bez-typu.example", "title" => "Bez typu"}
    ]

    insert(:serp_assessment,
      run: run,
      phrase: first.phrase,
      serp_snapshot: build(:serp_snapshot, phrase: first.phrase, results: results),
      labels: [%{"position" => 1, "page_type" => "direct_competitor"}, %{"position" => 2, "page_type" => "portal"}]
    )

    insert(:serp_assessment, run: run, phrase: second.phrase, labels: labels(%{"blog" => 10}))

    insert(:serp_assessment,
      run: run,
      phrase: empty.phrase,
      serp_snapshot: build(:serp_snapshot, phrase: empty.phrase, results: []),
      labels: []
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#niche-evidence-first-pages #first-page-#{first.id}:not([open]) summary [data-part=first-page-phrase]",
             first.phrase.phrase
           )

    assert has_element?(
             view,
             "#first-page-#{first.id} summary [data-part=first-page-label]",
             "When someone types into Google:"
           )

    assert has_element?(
             view,
             "#niche-phrases-#{first.id} [data-part=sites]",
             "lodowisko-testowe.example, dziwny-adres.example, bez-typu.example"
           )

    refute has_element?(view, "#niche-phrases-#{first.id} [data-part=more-sites]")
    assert has_element?(view, "#niche-phrases-#{empty.id}", "no results")
    refute has_element?(view, "#niche-phrases-#{empty.id} [data-part=sites]")
    assert has_element?(view, "#first-page-#{first.id} summary", "3 results")

    assert has_element?(
             view,
             "#first-page-#{first.id} a[href='https://lodowisko-testowe.example/wypozyczalnia'][rel~=noopener]",
             "lodowisko-testowe.example"
           )

    assert has_element?(view, "#first-page-#{first.id} li:nth-child(1)", "Wypożyczalnia testowa")
    assert has_element?(view, "#first-page-#{first.id} li:nth-child(1) [data-part=page-type]", "business like yours")
    assert has_element?(view, "#first-page-#{first.id} li:nth-child(2)", "dziwny-adres.example")
    refute has_element?(view, "#first-page-#{first.id} li:nth-child(2) a")
    assert has_element?(view, "#first-page-#{first.id} li:nth-child(2) [data-part=page-type]", "big portal")
    assert has_element?(view, "#first-page-#{first.id} li:nth-child(3) a[href='http://bez-typu.example/']")
    refute has_element?(view, "#first-page-#{first.id} li:nth-child(3) [data-part=page-type]")

    assert has_element?(view, "#first-page-#{second.id}:not([open]) summary", "10 results")
    assert has_element?(view, "#first-page-#{second.id} [data-part=page-type]", "guide or blog")
    assert has_element?(view, "#first-page-#{empty.id}", "Google showed no results for this search.")
    refute has_element?(view, "#first-page-#{unchecked.id}")

    assert has_element?(
             view,
             "#page-type-direct_competitor [data-part=site] a[href='https://lodowisko-testowe.example/wypozyczalnia']",
             "lodowisko-testowe.example"
           )

    assert has_element?(view, "#page-type-portal [data-part=site]", "dziwny-adres.example")
    refute has_element?(view, "#page-type-portal [data-part=site] a")
    refute has_element?(view, "#page-type-legend", "bez-typu.example")
  end

  test "a site found on several first pages is listed once under its type, with how many times", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)

    for volume <- [900, 500] do
      checked = phrase_in_niche(run, niche, %{volume: volume, cpc: nil})
      insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"forum" => 10}))
    end

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert view
           |> element("#page-type-forum [data-part=sites]")
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("[data-part=site]")
           |> Enum.count() == 10

    assert has_element?(view, "#page-type-forum [data-part=site]:first-child", "×2")
  end

  test "a Niche with no checked Phrase says its first page wasn't checked, in the card and in its row", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    demand = cut_off(:skip_below) + 5
    phrase_in_niche(run, niche, %{volume: demand, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-decision[data-kind=harder] #niche-label", "First page not checked")

    assert has_element?(
             view,
             "#niche-verdict",
             "People in Poland search for this about #{Format.integer(demand)} times a month, but I haven't checked " <>
               "who is on Google's first page (the first 10 results it shows), so I can't tell how hard it is to get onto it."
           )

    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "Not checked")
    assert has_element?(view, "#niche-fact-first-page [data-part=note]", "who is on Google's first page")
    assert has_element?(view, "#niche-evidence-first-pages:not([open]) [data-part=count]", "not checked")

    assert has_element?(
             view,
             "#niche-evidence-first-pages #first-pages-unchecked",
             "I haven't checked who is on Google's first page for these searches."
           )

    refute has_element?(view, "#first-pages")
    refute has_element?(view, "#niche-competitors")
    refute has_element?(view, "#niche-first-page")
    assert has_element?(view, "#niche-evidence-prices [data-part=count]", "nobody to check")
  end

  test "a run without a city has no city column", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 30, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-detail")
    assert has_element?(view, "#niche-other-phrases-volumes[colspan='1']")
    refute has_element?(view, "#niche-other-phrases-city")
  end

  test "a New Idea run without a season or an ad click price has two facts and no position column", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page"]
    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "1 of 10 results")
    assert has_element?(view, "#niche-fact-first-page [data-part=note]", "on Google is a business like yours")
    refute has_element?(view, "#niche-phrases-position")
  end

  test "an Existing Site run's third fact and last column show the site's Current Positions", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    ranked = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    ranked |> Ecto.Changeset.change(current_position: Decimal.new("13.7")) |> Repo.update!()
    phrase_in_niche(run, niche, %{volume: 10, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-fact-position [data-part=note]", "is your site's best position on Google")
    assert has_element?(view, "#niche-fact-position [data-part=value]", "13.7")
    assert has_element?(view, "#niche-other-phrases-position", "Your position")
    assert has_element?(view, "#niche-phrases-#{ranked.id}", "13.7")
    assert has_element?(view, "#app-status #run-domain", "strona-testowa.pl")
  end

  test "international domains are shown in their Unicode form: the site's, Google's results' and competitors'", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "xn--w-uga1v8h.pl"})
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 900, cpc: nil})

    results = [
      %{
        "position" => 1,
        "url" => "https://xn--mnchen-3ya.de/hotel",
        "domain" => "xn--mnchen-3ya.de",
        "title" => "Hotel"
      }
    ]

    insert(:serp_assessment,
      run: run,
      phrase: checked.phrase,
      serp_snapshot: build(:serp_snapshot, phrase: checked.phrase, results: results),
      labels: [%{"position" => 1, "page_type" => "direct_competitor"}]
    )

    price_check = insert(:price_check, run: run, niche: niche, status: :done)

    competitor =
      insert(:competitor_page,
        price_check: price_check,
        domain: "xn--r8jz45g.jp",
        url: "https://xn--r8jz45g.jp/",
        outcome: :no_prices,
        facts: comparison_facts(%{})
      )

    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    insert(:scanned_page, site_scan: site_scan, url: "https://xn--w-uga1v8h.pl/", cluster_id: niche.id)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#app-status #run-domain", "żółw.pl")
    assert has_element?(view, "#first-page-#{checked.id} li:nth-child(1) a", "münchen.de")
    assert has_element?(view, "#page-type-direct_competitor [data-part=site] a", "münchen.de")
    assert has_element?(view, "#niche-competitors", "The one business like yours on it: münchen.de.")
    assert has_element?(view, "#competitor-page-#{competitor.id} [data-part=domain]", "例え.jp")
    assert has_element?(view, "#page-comparison-competitor-#{competitor.id} [data-part=domain]", "例え.jp")
  end

  test "all the Niche's Phrases show after clicking the button that names their count", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    phrases = Enum.map(1..12, &phrase_in_niche(run, niche, %{volume: 100 - &1, cpc: nil}))
    last = List.last(phrases)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    refute has_element?(view, "#niche-phrases-#{last.id}")

    view |> element("#all-phrases", "All 12 searches") |> render_click()

    assert has_element?(view, "#niche-phrases-#{last.id}")
    refute has_element?(view, "#all-phrases")
  end

  test "a Harder Niche against medium competition says getting onto the first page is possible, but not at once",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    demand = cut_off(:skip_below) + 1
    niche = harder_niche(run, demand, labels(%{"direct_competitor" => 3, "blog" => 4, "portal" => 3}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-decision[data-kind=harder] #niche-label.text-on-app-2", "Possible, but not at once")

    assert has_element?(
             view,
             "#niche-verdict",
             "People in Poland search for this about #{Format.integer(demand)} times a month, " <>
               "but 3 of the 10 results on Google's first page (the first 10 results it shows) are businesses like yours. Getting onto it is possible, but not at once."
           )
  end

  test "a checked first page where Google showed no results says so in the card and draws no bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    demand = cut_off(:skip_below)
    checked = phrase_in_niche(run, niche, %{volume: demand, cpc: nil})

    insert(:serp_assessment,
      run: run,
      phrase: checked.phrase,
      serp_snapshot: build(:serp_snapshot, phrase: checked.phrase, results: []),
      labels: []
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#niche-verdict",
             "People in Poland search for this about #{Format.integer(demand)} times a month, and Google's first page (the first 10 results it shows) " <>
               "shows no results for these searches. A good page can get onto it."
           )

    assert has_element?(view, "#niche-fact-first-page [data-part=value]", "No results")
    assert has_element?(view, "#niche-fact-first-page [data-part=note]", "on Google's first page for these searches")
    assert has_element?(view, "#niche-evidence-first-pages [data-part=count]", "0 results")
    assert has_element?(view, "#niche-competitors", "No business like yours is on it.")
    refute has_element?(view, "#niche-first-page")
    refute has_element?(view, "#niche-first-page-legend")
    assert has_element?(view, "#first-page-#{checked.id}", "Google showed no results for this search.")
  end

  test "the third fact is the season when the twelve months clearly show one", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    trend = monthly_trend(2025, [10, 10, 10, 10, 60, 90, 80, 10, 10, 10, 10, 10])
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: "1.10", trend: trend})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page", "niche-fact-season"]
    assert has_element?(view, "#niche-fact-season [data-part=value]", "May to July")
    assert has_element?(view, "#niche-fact-season [data-part=note]", "is when people search most")
  end

  test "a flat year has no season, so the third fact is the ad click price", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    trend = monthly_trend(2025, List.duplicate(cut_off(:skip_below), 12))
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: "1.10", trend: trend})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page", "niche-fact-cpc"]
    assert has_element?(view, "#niche-fact-cpc [data-part=value]", "$1.10")
  end

  test "opening a row of evidence shows it and opening it again closes it", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 2, "blog" => 8}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    for row <- ["phrases", "first-pages", "prices"] do
      view |> element("#niche-evidence-#{row} > summary") |> render_click()
      assert has_element?(view, "#niche-evidence-#{row}[open]")
    end

    assert has_element?(view, "#niche-evidence-phrases[open] #niche-phrases-#{checked.id}")
    assert has_element?(view, "#niche-evidence-first-pages[open] #first-page-#{checked.id}:not([open])")
    assert has_element?(view, "#niche-evidence-prices[open] #check-prices")

    view |> element("#first-page-#{checked.id} > summary") |> render_click()
    assert has_element?(view, "#first-page-#{checked.id}[open]")

    view |> element("#niche-evidence-phrases > summary") |> render_click()
    assert has_element?(view, "#niche-evidence-phrases:not([open])")
    assert has_element?(view, "#niche-evidence-first-pages[open]")
  end

  test "a crafted row to open or first page to show changes nothing", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    render_hook(view, "toggle_evidence", %{"row" => "not-a-row"})
    render_hook(view, "open_first_page", %{"id" => "x1"})

    refute has_element?(view, "#niche-evidence details[open]")
  end

  test "\"and N more\" in the searches table opens Google's first page of that search and scrolls to it", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 200, cpc: nil})

    for checked <- [first, second] do
      insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"blog" => 10}))
    end

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    view |> element("#niche-evidence-phrases > summary") |> render_click()
    view |> element("#niche-phrases-#{second.id} [data-part=more-sites]") |> render_click()

    assert_push_event(view, "niche-evidence:scroll", %{id: "first-page-" <> second_id})
    assert second_id == to_string(second.id)
    assert has_element?(view, "#niche-evidence-first-pages[open] #first-page-#{second.id}[open]")
    assert has_element?(view, "#first-page-#{first.id}:not([open])")
    assert has_element?(view, "#niche-evidence-phrases[open]")
  end

  test "the first-page row names the businesses like yours on it, most frequent first, each domain once", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {domains_by_phrase, sentence} <- [
          {[["jeden-konkurent.example"]], "The one business like yours on it: jeden-konkurent.example."},
          {[["b-konkurent.example", "a-konkurent.example"], ["b-konkurent.example", "c-konkurent.example"]],
           "The businesses like yours on it: b-konkurent.example, a-konkurent.example and c-konkurent.example."},
          {[
             ["a-konkurent.example", "b-konkurent.example"],
             ["c-konkurent.example", "d-konkurent.example"],
             ["d-konkurent.example", "e-konkurent.example"]
           ],
           "The businesses like yours on it: d-konkurent.example, a-konkurent.example, b-konkurent.example and 2 more."}
        ] do
      # Existing Site
      run = awaiting_choice_run(scope)
      niche = insert(:niche, run: run)

      for domains <- domains_by_phrase do
        checked = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
        direct_competitors_on_first_page(run, checked, domains)
      end

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

      assert has_element?(view, "#niche-evidence-first-pages #niche-competitors", sentence)
    end
  end

  test "the prices row opens by itself while a Price Check is checking and stays open when it finishes", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :checking)
    page = insert(:competitor_page, price_check: price_check)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-evidence-prices[open] [data-part=count]", "checking…")

    page |> Ecto.Changeset.change(outcome: :no_prices) |> Repo.update!()
    price_check |> Ecto.Changeset.change(status: :done) |> Repo.update!()
    send(view.pid, {:price_check_updated, niche.id})

    assert has_element?(view, "#niche-evidence-prices[open] [data-part=count]", "1 page read")
    assert has_element?(view, "#niche-evidence-prices #competitor-page-#{page.id}")
  end

  test "a failed Price Check opens the prices row by itself", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :failed, error: "No OpenAI API key")
    insert(:competitor_page, price_check: price_check)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-evidence-prices[open] [data-part=count]", "couldn't check")
    assert has_element?(view, "#niche-evidence-prices #competitor-prices-error")
  end

  test "a Price Check that finished before the page opened leaves its row closed, counting the pages read", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :done)
    insert_list(2, :competitor_page, price_check: price_check, outcome: :no_prices)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-evidence-prices:not([open]) [data-part=count]", "2 pages read")
  end

  test "a Price Check update keeps the rows as the User set them", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :checking)
    insert(:competitor_page, price_check: price_check)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    view |> element("#niche-evidence-prices > summary") |> render_click()
    view |> element("#niche-evidence-phrases > summary") |> render_click()

    send(view.pid, {:price_check_updated, niche.id})

    assert has_element?(view, "#niche-evidence-prices:not([open]) [data-part=count]", "checking…")
    assert has_element?(view, "#niche-evidence-phrases[open]")

    price_check |> Ecto.Changeset.change(status: :failed, error: "No OpenAI API key") |> Repo.update!()
    send(view.pid, {:price_check_updated, niche.id})

    assert has_element?(view, "#niche-evidence-prices:not([open]) [data-part=count]", "couldn't check")
    assert has_element?(view, "#niche-evidence-phrases[open]")
  end

  test "opening another topic starts with every row closed again", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    first = go_niche(run, cut_off(:skip_below) + 10, %{})
    second = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: first.id]}")
    view |> element("#niche-evidence-phrases > summary") |> render_click()

    render_patch(view, ~p"/app/runs/#{run}/results?#{[niche: second.id]}")

    assert has_element?(view, "#niche-detail[data-niche-id='#{second.id}'] #niche-evidence-phrases:not([open])")
  end

  test "an Existing Site run's views lead to \"Your site\"", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, ~s(#results-views #view-site[href="/app/runs/#{run.id}/site"]), "Your site")
  end

  test "a New Idea run's views have no \"Your site\" and its topics say nothing about a site's pages", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    start = go_niche(run, cut_off(:skip_below) + 10, %{})
    go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    refute has_element?(view, "#view-site")
    refute has_element?(view, "[data-part=site-page]")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: start.id]}")

    refute has_element?(view, "#niche-site-page")
  end

  test "once the site's pages are matched Start Here, the cards, the rows and the detail say whether the site has a page",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    with_page = go_niche(run, cut_off(:skip_below) + 10, %{})
    without_page = go_niche(run, cut_off(:skip_below), %{})
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    page = insert(:scanned_page, site_scan: site_scan, cluster_id: with_page.id, facts: %{"word_count" => 300})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here #niche-fact-site-page #niche-site-page", "You have a page: #{page.url}")
    assert has_element?(view, "#runner-up-#{without_page.id}-site-page", "No page yet")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")

    assert has_element?(view, "#niche-row-#{with_page.id}-site-page", "You have a page: #{page.url}")
    assert has_element?(view, "#niche-row-#{without_page.id}-site-page", "No page yet")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: with_page.id]}")

    assert has_element?(
             view,
             ~s(#niche-fact-site-page #niche-site-page a[href="#{page.url}"][target=_blank][rel="noopener noreferrer nofollow"]),
             page.url
           )

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page", "niche-fact-site-page"]

    assert has_element?(view, ~s(#niche-site-page a[data-part=site-page-address].break-all))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: without_page.id]}")

    assert has_element?(view, "#niche-site-page.break-words", "No page yet: your site has no page about this.")
    refute has_element?(view, "#niche-site-page.break-all")
    refute has_element?(view, "#niche-site-page .break-all")
  end

  test "a matched page whose address is not a web address is shown as text, never as a link", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = niche_with_search(run: run)
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    insert(:scanned_page,
      site_scan: site_scan,
      url: "javascript:alert(1)",
      cluster_id: niche.id,
      facts: %{"word_count" => 300}
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-site-page", "You have a page: javascript:alert(1)")
    assert has_element?(view, "#niche-site-page [data-part=site-page-address].break-all", "javascript:alert(1)")
    refute has_element?(view, "#niche-site-page a")
  end

  test "topics say nothing about the site's pages until they are matched", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = go_niche(run, cut_off(:skip_below), %{})
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{})
    insert(:scanned_page, site_scan: site_scan, cluster_id: niche.id, facts: %{"word_count" => 300})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here")
    refute has_element?(view, "[data-part=site-page]")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    refute has_element?(view, "#niche-site-page")
    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page"]
  end

  test "when another fact takes the third place the site's page is said in the searches row", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    ranked = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: "2.40"})
    ranked |> Ecto.Changeset.change(current_position: Decimal.new("4.0")) |> Repo.update!()
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    insert(:scanned_page, site_scan: site_scan, cluster_id: niche.id, facts: %{"word_count" => 300})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert fact_ids(view) == ["niche-fact-demand", "niche-fact-first-page", "niche-fact-cpc"]
    assert has_element?(view, "#niche-evidence-phrases #niche-site-page", "You have a page")
    refute has_element?(view, "#niche-fact-position")
  end

  test "Start Here lists the site's problems before the topic, with a link to Your site", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    robots_txt = %{"present" => true, "blocks_site" => true}

    insert(:site_scan,
      run: run,
      status: :done,
      facts: %{"https" => false, "robots_txt" => robots_txt, "sitemap" => %{"found" => false}}
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here #site-fixes h3", "Fix these on your site first")
    assert has_element?(view, "#start-here > div:first-child + #site-fixes + #niche-decision + #niche-evidence")
    assert has_element?(view, "#site-fix-1[data-check=https]", "Your site doesn't open over a secure connection (https).")

    assert has_element?(
             view,
             "#site-fix-2[data-check=robots_txt]",
             "Your robots.txt tells Google to stay out of the whole site."
           )

    refute has_element?(view, "#site-fix-3")
    refute has_element?(view, "#site-fixes-more")
    assert has_element?(view, ~s(#site-fixes-link[href="/app/runs/#{run.id}/site"]), "See all on Your site")
    assert lime_buttons(view) == 0
  end

  test "Start Here lists the site's problems in the order of Your site, topics without a page first", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    finished_site_scan(run, %{"https" => false, "matching" => %{"done" => true}})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#site-fix-1[data-check=niches_without_page]")
    assert has_element?(view, "#site-fix-2[data-check=https]")
    refute has_element?(view, "#site-fix-3")
  end

  test "with more than three problems Start Here lists the first three and counts the rest", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    site_scan = finished_site_scan(run, %{"https" => false, "robots_txt" => %{"blocks_site" => true}})
    insert(:scanned_page, site_scan: site_scan, http_status: 404)
    insert(:scanned_page, site_scan: site_scan, facts: %{"word_count" => 300})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#site-fix-1[data-check=https]")
    assert has_element?(view, "#site-fix-2[data-check=robots_txt]")

    assert has_element?(
             view,
             "#site-fix-3[data-check=broken_links]",
             "1 link on your site leads to a page that doesn't exist."
           )

    refute has_element?(view, "#site-fix-4")
    assert has_element?(view, "#site-fixes-more", "and 1 more problem")
  end

  test "more than one problem left over is counted in the plural", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    home_page = "https://strona-testowa.pl/"

    site_scan =
      finished_site_scan(run, %{
        "https" => false,
        "robots_txt" => %{"blocks_site" => true},
        "home_page" => home_page
      })

    insert(:scanned_page, site_scan: site_scan, url: home_page, facts: %{"word_count" => 300, "noindex" => true})
    insert(:scanned_page, site_scan: site_scan, http_status: 404)
    insert(:scanned_page, site_scan: site_scan, facts: %{"word_count" => 300})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#site-fix-3[data-check=noindex]")
    assert has_element?(view, "#site-fixes-more", "and 2 more problems")
  end

  test "a finished scan with nothing to fix adds nothing to Start Here", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    finished_site_scan(run, %{"https" => true, "sitemap" => %{"found" => false}})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here")
    refute has_element?(view, "#site-fixes")
    refute has_element?(view, "#site-fixes-progress")
  end

  test "while the site is being read Start Here shows how far it got, and the problems once it is read", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    site_scan = insert(:site_scan, run: run, status: :scanning, pages_read: 2, facts: %{"https" => false})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here #site-fixes-progress", "I'm reading strona-testowa.pl: 2 pages so far.")
    refute has_element?(view, "#site-fixes")

    SiteScans.finish(site_scan, :done)

    assert has_element?(view, "#site-fix-1[data-check=https]")
    refute has_element?(view, "#site-fixes-progress")
  end

  test "a failed scan or a run without a scan adds nothing to Start Here", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    failed = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(failed, cut_off(:skip_below), %{})
    insert(:site_scan, run: failed, status: :failed, error: "The site could not be opened", facts: %{"https" => false})
    without_scan = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(without_scan, cut_off(:skip_below), %{})

    for run <- [failed, without_scan] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

      assert has_element?(view, "#start-here")
      refute has_element?(view, "#site-fixes")
      refute has_element?(view, "#site-fixes-progress")
    end
  end

  test "a New Idea run's Start Here has no site problems", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})

    # Rejecting and choosing, both gone

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here")
    refute has_element?(view, "#site-fixes")
    refute has_element?(view, "#site-fixes-progress")
  end

  test "the site's problems show even when no topic is worth starting with", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    low = insert(:niche, run: run)
    phrase_in_niche(run, low, %{volume: cut_off(:skip_below) - 1, cpc: nil})
    finished_site_scan(run, %{"https" => false})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    refute has_element?(view, "#start-here")
    assert has_element?(view, "#answer-view > #site-fixes #site-fix-1[data-check=https]")
  end

  test "the site's problems show only on the answer view, never on the other views or in a topic's detail", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = go_niche(run, cut_off(:skip_below), %{})
    finished_site_scan(run, %{"https" => false})

    for query <- [[view: "topics"], [view: "phrases"], [view: "rejected"], [niche: niche.id]] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{query}")

      refute has_element?(view, "#site-fixes")
    end
  end

  test "a run deleted while its site is being read sends the User back to the runs list", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    site_scan = insert(:site_scan, run: run, status: :scanning, pages_read: 2, facts: %{})
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    Repo.delete!(run)

    SiteScans.broadcast_updated(site_scan)

    assert {"/app/runs", %{"error" => "Research not found"}} = assert_redirect(view)
  end

  test "on a phone the site's problems stack and long addresses in them wrap", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(run, cut_off(:skip_below), %{})
    finished_site_scan(run, %{"https" => false})
    scanning_run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    go_niche(scanning_run, cut_off(:skip_below), %{})
    insert(:site_scan, run: scanning_run, status: :scanning, pages_read: 1)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#site-fixes.flex-col")
    assert has_element?(view, "#site-fix-1.break-words.min-w-0")

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{scanning_run}/results")

    assert has_element?(view, "#site-fixes-progress.break-words.min-w-0")
  end

  test "an Existing Site run marks the Niche's Quick Wins next to their position and counts them in the summary line",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    quick_win = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    quick_win |> Ecto.Changeset.change(current_position: Decimal.new("13.7")) |> Repo.update!()
    top = phrase_in_niche(run, niche, %{volume: 20, cpc: nil})
    top |> Ecto.Changeset.change(current_position: Decimal.new("2.0")) |> Repo.update!()

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-phrases-#{quick_win.id}-quick-win", "quick win")
    refute has_element?(view, "#niche-phrases-#{top.id}-quick-win")
    assert has_element?(view, "#niche-quick-win-count", "1 quick win")
  end

  test "a Niche without Quick Wins names none in its summary line", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 20, cpc: nil})
    top |> Ecto.Changeset.change(current_position: Decimal.new("2.0")) |> Repo.update!()

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    refute has_element?(view, "#niche-quick-win-count")
    refute has_element?(view, "[data-part=quick-win]")
  end

  test "\"All searches\" of an Existing Site run shows each Phrase's position and marks the Quick Wins", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    quick_win = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    quick_win |> Ecto.Changeset.change(current_position: Decimal.new("9.0")) |> Repo.update!()
    unranked = phrase_in_niche(run, niche, %{volume: 20, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=phrases")

    assert has_element?(view, "#phrases-#{quick_win.id}", "your site's position 9.0")
    assert has_element?(view, "#phrases-#{quick_win.id}-quick-win", "quick win")
    assert has_element?(view, "#phrases-#{unranked.id}", "your site doesn't show up")
    refute has_element?(view, "#phrases-#{unranked.id}-quick-win")
  end

  test "a crafted choose or reject event does nothing on any view or run: no page, no job, no navigation", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    ready = awaiting_choice_run(scope)
    niche = go_niche(ready, cut_off(:skip_below), %{})
    # Before Step 7, live updates and access
    stopped = awaiting_choice_run(scope, %{status: :stopped})
    stopped_niche = go_niche(stopped, cut_off(:skip_below), %{})
    before_step_7 = 1..4 |> Map.new(&{&1, :done}) |> Map.put(5, :running) |> build_run_steps()
    sorting = insert(:run, account: scope.account, status: :running, steps: before_step_7)
    sorting_niche = niche_with_search(run: sorting)

    paths = [
      ~p"/app/runs/#{ready}/results",
      ~p"/app/runs/#{ready}/results?view=topics",
      ~p"/app/runs/#{ready}/results?#{[niche: niche.id]}",
      ~p"/app/runs/#{stopped}/results?#{[niche: stopped_niche.id]}",
      ~p"/app/runs/#{sorting}/results?#{[niche: sorting_niche.id]}"
    ]

    for path <- paths do
      {:ok, view, _html} = live(conn, path)

      render_hook(view, "choose", %{"niche_id" => niche.id})
      render_hook(view, "reject", %{"niche_id" => niche.id})

      assert render(view) =~ "results"
      refute has_element?(view, "#flash-error")
    end

    for untouched <- [niche, stopped_niche, sorting_niche] do
      assert Repo.get!(Niche, untouched.id).status == :proposed
    end

    assert Repo.all(Page) == []
    refute_enqueued(worker: WriteBrief)
  end

  test "a stopped run's opened Niche has no note about choosing", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{status: :stopped})
    niche = niche_with_search(run: run)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-detail[data-niche-id='#{niche.id}'] #niche-decision")
    refute has_element?(view, "#reject-niche")
    refute has_element?(view, "#results-run-stopped")
    refute element_text(view, "#niche-detail") =~ ~r/choose|resume/i
  end

  test "check prices sent from the topics view changes nothing", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below), cpc: nil})
    direct_competitors_on_first_page(run, checked, ["konkurent-testowy.example"])

    {:ok, topics_view, _html} = live(conn, ~p"/app/runs/#{run}/results?view=topics")
    render_hook(topics_view, "check_prices", %{})

    assert Repo.get!(Niche, niche.id).status == :proposed
    assert Repo.get_by(PriceCheck, cluster_id: niche.id) == nil
    refute_enqueued(worker: CheckCompetitorPrices)
  end

  test "Start Here's evidence works in place on the answer view: rows open, all searches show and prices get checked",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 300, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) + 200, cpc: nil})
    direct_competitors_on_first_page(run, first, ["konkurent-testowy.example"])
    insert(:serp_assessment, run: run, phrase: second.phrase, labels: labels(%{"blog" => 10}))
    more = Enum.map(1..11, &phrase_in_niche(run, niche, %{volume: &1, cpc: nil}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    view |> element("#start-here #niche-evidence-phrases > summary") |> render_click()
    assert has_element?(view, "#niche-evidence-phrases[open] #niche-phrases-#{first.id}")
    refute has_element?(view, "#niche-phrases-#{List.first(more).id}")

    view |> element("#all-phrases") |> render_click()
    assert has_element?(view, "#niche-phrases-#{List.first(more).id}")

    view |> element("#niche-phrases-#{second.id} [data-part=more-sites]") |> render_click()
    assert_push_event(view, "niche-evidence:scroll", %{id: "first-page-" <> second_id})
    assert second_id == to_string(second.id)
    assert has_element?(view, "#niche-evidence-first-pages[open] #first-page-#{second.id}[open]")

    view |> element("#niche-evidence-prices > summary") |> render_click()
    view |> element("#check-prices") |> render_click()

    assert %PriceCheck{status: :checking} = Repo.get_by!(PriceCheck, cluster_id: niche.id)
    assert_enqueued(worker: CheckCompetitorPrices)
    assert has_element?(view, "#start-here #niche-evidence-prices[open] #competitor-prices-status")
    assert has_element?(view, "#answer-view #answer")
  end

  test "a stored page of a topic, written, being written or failed, is not linked anywhere on the results", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {status, brief} <- [{:ready, build(:brief)}, {:writing, nil}, {:failed, nil}] do
      run = awaiting_choice_run(scope)
      niche = go_niche(run, cut_off(:skip_below), %{status: :chosen})
      insert(:page, run: run, niche: niche, status: status, brief: brief)

      for path <- [
            ~p"/app/runs/#{run}/results",
            ~p"/app/runs/#{run}/results?view=topics",
            ~p"/app/runs/#{run}/results?#{[niche: niche.id]}"
          ] do
        {:ok, view, _html} = live(conn, path)

        refute has_element?(view, "a[href^='/app/pages']")
        refute has_element?(view, "#open-page, #my-pick-open-page, #choose-niche, #my-pick-choose")
        refute element_text(view, "#results") =~ ~r/page plans?|\bbriefs?\b/i
      end

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
      assert has_element?(view, "#niche-detail #niche-decision")
      refute has_element?(view, "#reject-niche")
    end
  end

  test "before Step 7 has finished the Phrases so far show without an answer or a Niche", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    statuses = 1..4 |> Map.new(&{&1, :done}) |> Map.put(5, :running)
    run = insert(:run, account: scope.account, status: :running, steps: build_run_steps(statuses))
    niche = insert(:niche, run: run)
    kept = phrase_in_niche(run, niche, %{volume: 80, cpc: nil})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[view: "answer", niche: niche.id]}")

    assert has_element?(view, "#results > h1#results-headline.sr-only", "What they type")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("h1") |> Enum.count() == 1
    assert visible_label_count(view, "What they type") == 1
    assert has_element?(view, "#results-not-ready", "The answer is still taking shape.")

    assert has_element?(
             view,
             "#results-not-ready",
             "The answer and what people look for will show up here once the research is done."
           )

    refute has_element?(view, "#results-not-ready", ~r/step \d/i)
    assert has_element?(view, "#results > #results-views:first-child ~ #results-not-ready")
    assert has_element?(view, "#app-status #results-status-line", ~r/\S/)
    assert element_text(view, "#app-context") == "/ #{RunDisplay.context_line(run)}"
    refute has_element?(view, "#run-asked")
    refute has_element?(view, "#run-description")
    refute has_element?(view, "#run-parameters")
    refute has_element?(view, "#app-note")
    refute has_element?(view, "#results-status-line", ~r/step \d/i)
    assert has_element?(view, "#phrases-#{kept.id}", kept.phrase.phrase)
    assert has_element?(view, "#view-answer[aria-disabled]")
    assert has_element?(view, "#view-phrases[aria-current=page]")
    assert current_tab_count(view) == 1
    assert has_element?(view, "#view-niches[aria-disabled] [data-part=count]", "1")
    assert has_element?(view, "#view-rejected[aria-disabled]")
    assert has_element?(view, "#back-to-run[href='/app/runs/#{run.id}']")
    refute has_element?(view, "#results-explainer")
    refute has_element?(view, "#answer")
    refute has_element?(view, "#start-here")
    # Competitor prices
    refute has_element?(view, "#niche-detail")
  end

  test "the answer fills in when Step 7 finishes while the screen is open", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    statuses = 1..6 |> Map.new(&{&1, :done}) |> Map.put(7, :running)
    run = insert(:run, account: scope.account, status: :running, steps: build_run_steps(statuses))
    go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    refute has_element?(view, "#answer")

    RunStep
    |> Repo.get_by!(run_id: run.id, number: 7)
    |> Ecto.Changeset.change(status: :done)
    |> Repo.update!()

    Research.broadcast_run_updated(run)

    assert has_element?(view, "#results-headline", "Yes, people search for this, but not many.")
    assert has_element?(view, "#start-here #niche-decision")
  end

  test "progress of a running Step leaves the results as they are", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    go_niche(run, cut_off(:skip_below), %{})
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    Research.broadcast_progress(run, %{step: 5, checked: 1, total: 2})
    Phoenix.PubSub.broadcast(Dirmoon.PubSub, "run:#{run.id}", {:step_progress, run.id, 5})

    assert has_element?(view, "#start-here #niche-decision")
  end

  test "another Account's run sends the User back to the runs list", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(%{account: insert(:account)})

    assert {:error, {:live_redirect, %{to: "/app/runs", flash: flash}}} = live(conn, ~p"/app/runs/#{run}/results")
    assert flash["error"] == "Research not found"
  end

  test "a malformed run id sends the User back to the runs list", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    assert {:error, {:live_redirect, %{to: "/app/runs"}}} = live(conn, "/app/runs/nie-liczba/results")
  end

  test "a signed-out visitor is sent to sign in", %{conn: conn} do
    run = awaiting_choice_run(%{account: insert(:account)})

    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/app/runs/#{run}/results")
  end

  test "a run deleted while the results are open sends the User back to the runs list", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    Repo.delete!(run)

    Research.broadcast_run_updated(run)

    assert {"/app/runs", %{"error" => "Research not found"}} = assert_redirect(view)
  end

  test "a run deleted before a price check update reaches the results sends the User back to the runs list", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    Repo.delete!(run)

    send(view.pid, {:price_check_updated, niche.id})

    assert {"/app/runs", %{"error" => "Research not found"}} = assert_redirect(view)
  end

  test "a price check update re-reads the run, so the results follow a Step 7 run again meanwhile", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below), %{})
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")
    assert has_element?(view, "#start-here[data-niche-id='#{niche.id}']")

    run.id
    |> step_row(7)
    |> RunStep.reset_changeset()
    |> Repo.update!()

    send(view.pid, {:price_check_updated, niche.id})

    refute has_element?(view, "#start-here")
  end

  test "a run whose Step 7 stored the old rating output still opens its results with Recommendations", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    old_output = %{"niches" => 1, "worth" => 1, "weights" => %{"volume" => 0.4, "cpc" => 0.3, "weakness" => 0.3}}
    steps = build_run_steps(Map.new(1..7, &{&1, :done}), %{7 => old_output})
    run = insert(:run, account: scope.account, status: :awaiting_choice, steps: steps)
    run.id |> step_row(7) |> Ecto.Changeset.change(result: "1 topic rated, 1 worth going after") |> Repo.update!()
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#start-here[data-niche-id='#{niche.id}']")
    refute has_element?(view, "#results", "out of 10")
  end

  test "an Account with no research left still opens a past run's results", %{conn: conn} do
    account = insert(:account, unpaid_access: false)
    user = insert(:user, memberships: [%Membership{account: account}])
    conn = log_in_user(conn, user)
    run = awaiting_choice_run(%{account: account})
    niche = go_niche(run, cut_off(:skip_below), %{})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results")

    assert has_element?(view, "#app-main #results #start-here[data-niche-id='#{niche.id}']")
  end

  test "a Niche with direct competitors on Google's first page offers to check their prices", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 2, "blog" => 8}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#niche-evidence-prices:not([open]) summary", "What competitors charge")
    assert has_element?(view, "#niche-evidence-prices [data-part=count]", "not checked yet")

    assert has_element?(
             view,
             "#check-prices-note",
             "I'll open the pages of up to #{PriceChecks.page_limit()} businesses like yours from Google's first page and copy the prices they state."
           )

    assert has_element?(view, "#check-prices", "Check competitor prices")
    refute has_element?(view, "#competitor-prices-none")

    view |> element("#check-prices") |> render_click()

    price_check = Repo.get_by!(PriceCheck, cluster_id: niche.id)
    assert_enqueued(worker: CheckCompetitorPrices, args: %{price_check_id: price_check.id})
    assert has_element?(view, "#niche-evidence-prices[open] [data-part=count]", "checking…")

    assert has_element?(
             view,
             "#competitor-prices-status",
             "I'm reading competitor pages and looking for prices: 0 of 2 pages done."
           )

    refute has_element?(view, "#check-prices")
  end

  test "a Niche without direct competitors on Google's first page says there is nobody to check", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"blog" => 10}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#competitor-prices-none",
             "No business like yours is on Google's first page for these searches"
           )

    refute has_element?(view, "#check-prices")
  end

  test "a finished check lists each competitor's page with its prices as written, or why there are none", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :done)

    found =
      insert(:competitor_page,
        price_check: price_check,
        google_position: 1,
        domain: "lodowisko-a.example",
        url: "https://lodowisko-a.example/",
        read_url: "https://lodowisko-a.example/cennik",
        outcome: :prices_found,
        offers: [
          %CompetitorOffer{name: "Wypożyczenie łyżew", price: "15 zł / h", quote: "Wypożyczenie łyżew 15 zł / h"},
          %CompetitorOffer{name: "Ostrzenie", price: "od 20,00 PLN", quote: "Ostrzenie od 20,00 PLN"}
        ]
      )

    no_prices =
      insert(:competitor_page,
        price_check: price_check,
        google_position: 2,
        read_url: "https://lodowisko-b.example/",
        outcome: :no_prices
      )

    unreadable = insert(:competitor_page, price_check: price_check, google_position: 3, outcome: :unreadable)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             ~s(#competitor-page-#{found.id} a[data-part=domain][href="https://lodowisko-a.example/cennik"][target=_blank][rel="noopener noreferrer"]),
             "lodowisko-a.example"
           )

    assert has_element?(view, "#competitor-page-#{found.id} [data-part=offer]", "Wypożyczenie łyżew: 15 zł / h")
    assert has_element?(view, "#competitor-page-#{found.id} [data-part=offer]", "Ostrzenie: od 20,00 PLN")
    assert has_element?(view, ~s(#competitor-page-#{no_prices.id} a[href="https://lodowisko-b.example/"]))

    assert has_element?(
             view,
             "#competitor-page-#{no_prices.id} [data-part=no-prices]",
             "I found no prices on this page"
           )

    assert has_element?(view, ~s(#competitor-page-#{unreadable.id} a[href="#{unreadable.url}"]), unreadable.domain)

    assert has_element?(
             view,
             "#competitor-page-#{unreadable.id} [data-part=unreadable]",
             "This page could not be opened"
           )

    assert has_element?(view, "#competitor-prices-source")
    refute has_element?(view, "#check-prices")
    refute has_element?(view, "#competitor-prices-status")
  end

  test "the prices appear when the check finishes, without reloading", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    view |> element("#check-prices") |> render_click()

    Mox.stub(Dirmoon.WebPageMock, :fetch, fn url ->
      {:ok, %{url: url, status: 200, redirects: [], content_type: "text/html", body: "<p>Doba 80 zł</p>"}}
    end)

    Mox.stub(Dirmoon.LLMMock, :structured, fn _request ->
      {:ok, %{"offers" => [%{"name" => "Doba", "price" => "80 zł", "quote" => "Doba 80 zł"}]}, Decimal.new("0.001")}
    end)

    price_check = Repo.get_by!(PriceCheck, cluster_id: niche.id)
    assert :ok = perform_job(CheckCompetitorPrices, %{price_check_id: price_check.id})

    assert has_element?(view, "#competitor-prices-list [data-part=offer]", "Doba: 80 zł")
    refute has_element?(view, "#competitor-prices-status")
  end

  test "a check whose job a restart lost shows as failed with a plain reason, and the button checks again", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :checking)
    insert(:competitor_page, price_check: price_check)

    lost_job =
      %{price_check_id: price_check.id}
      |> CheckCompetitorPrices.new()
      |> Oban.insert!()
      |> Ecto.Changeset.change(state: "discarded", attempt: 3)
      |> Repo.update!()

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    assert has_element?(view, "#competitor-prices-status")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert has_element?(
             view,
             "#competitor-prices-error",
             "I couldn't check the prices. The check was interrupted before it finished. Try again."
           )

    view |> element("#check-prices") |> render_click()

    assert [%Oban.Job{id: new_job_id}] =
             all_enqueued(worker: CheckCompetitorPrices, args: %{price_check_id: price_check.id}, state: "available")

    refute new_job_id == lost_job.id
    assert has_element?(view, "#competitor-prices-status")
  end

  test "a failed check says it couldn't check, without the service's message, and offers to check again", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :failed, error: "No OpenAI API key")
    insert(:competitor_page, price_check: price_check)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#competitor-prices-error.text-app-warn", "I couldn't check the prices.")
    refute has_element?(view, "#competitor-prices-error", "OpenAI")

    refute has_element?(view, "#competitor-prices-list")

    view |> element("#check-prices") |> render_click()

    assert_enqueued(worker: CheckCompetitorPrices, args: %{price_check_id: price_check.id})
    assert has_element?(view, "#competitor-prices-status", "0 of 1 page done")
  end

  test "asking for prices of a Niche whose competitors are gone meanwhile says there is nobody to check", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})

    assessment =
      insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    Repo.delete!(assessment)

    view |> element("#check-prices") |> render_click()

    assert has_element?(view, "#flash-error", "so I have no prices to check")
    assert has_element?(view, "#competitor-prices-none")
    refute_enqueued(worker: CheckCompetitorPrices)
  end

  test "asking for prices of a Niche deleted meanwhile says it is not found", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    Repo.delete!(niche)

    view |> element("#check-prices") |> render_click()

    assert has_element?(view, "#flash-error", "Not found")
  end

  test "asking for prices while the results are being redone waits for them", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    RunStep |> Repo.get_by!(run_id: run.id, number: 7) |> Ecto.Changeset.change(status: :running) |> Repo.update!()

    view |> element("#check-prices") |> render_click()

    assert has_element?(view, "#flash-error", "I'll check prices when the results are ready")
    refute_enqueued(worker: CheckCompetitorPrices)
  end

  test "an Existing Site's Price Check compares my matched page with each competitor's page, with the sites linking to each",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)

    site_scan =
      insert(:site_scan,
        run: run,
        status: :done,
        facts: %{"matching" => %{"done" => true}, "linking_sites" => %{"checked" => true, "count" => 1_250}}
      )

    my_page =
      insert(:scanned_page,
        site_scan: site_scan,
        url: "https://strona-testowa.pl/hotel",
        cluster_id: niche.id,
        facts: %{
          "word_count" => 420,
          "main_headings" => ["Hotel dla psów"],
          "sub_headings" => [%{"level" => 2, "text" => "Cennik"}],
          "structured_data_types" => [],
          "ways_to_act" => %{"phone_links" => 0, "email_links" => 0, "forms" => 0, "button_links" => 1}
        }
      )

    price_check = insert(:price_check, run: run, niche: niche, status: :done)

    competitor =
      insert(:competitor_page,
        price_check: price_check,
        domain: "hotel-a.example",
        url: "https://hotel-a.example/",
        read_url: "https://hotel-a.example/cennik",
        outcome: :prices_found,
        linking_sites: 31,
        facts: comparison_facts(%{"word_count" => 1_900, "structured_data_types" => ["LocalBusiness", "Offer"]})
      )

    without_prices =
      insert(:competitor_page,
        price_check: price_check,
        domain: "hotel-b.example",
        outcome: :no_prices,
        facts: comparison_facts(%{"ways_to_act" => %{"phone_links" => 0, "email_links" => 0, "forms" => 0}})
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#page-comparison h3", "Your page against theirs")
    assert has_element?(view, "#page-comparison-site[data-state=page] th", "Your page")

    assert has_element?(
             view,
             ~s(#page-comparison-site a[data-part=address][href="#{my_page.url}"][target=_blank][rel="noopener noreferrer nofollow"])
           )

    assert has_element?(view, "#page-comparison-site [data-part=words]", "420")
    assert has_element?(view, "#page-comparison-site [data-part=headings]", "1 main, 1 smaller")
    assert has_element?(view, "#page-comparison-site [data-part=structured-data]", "No")
    assert has_element?(view, "#page-comparison-site [data-part=states-price]", "—")
    assert has_element?(view, "#page-comparison-site [data-part=contact]", "None")
    assert has_element?(view, "#page-comparison-site [data-part=linking-sites]", "1,250")
    refute has_element?(view, "#page-comparison-site [data-part=note]")

    row = "#page-comparison-competitor-#{competitor.id}"

    assert has_element?(
             view,
             ~s(#{row} a[data-part=domain][href="https://hotel-a.example/cennik"][rel="noopener noreferrer nofollow"]),
             "hotel-a.example"
           )

    assert has_element?(view, "#{row} [data-part=words]", "1,900")
    assert has_element?(view, "#{row} [data-part=headings]", "1 main, 4 smaller")
    assert has_element?(view, "#{row} [data-part=structured-data]", "Yes")
    assert has_element?(view, ~s(#{row} [data-part=structured-data] [title="LocalBusiness, Offer"]))
    assert has_element?(view, "#{row} [data-part=types]", "LocalBusiness, Offer")
    assert has_element?(view, "#{row} [data-part=states-price]", "Yes")
    assert has_element?(view, "#{row} [data-part=contact]", "Phone, e-mail, form")
    assert has_element?(view, "#{row} [data-part=linking-sites]", "31")

    other = "#page-comparison-competitor-#{without_prices.id}"
    assert has_element?(view, "#{other} [data-part=states-price]", "No")
    assert has_element?(view, "#{other} [data-part=contact]", "None")
    assert has_element?(view, "#{other} [data-part=linking-sites]", "—")

    assert has_element?(view, "#page-comparison-legend dt", "Structured data")

    assert has_element?(
             view,
             "#page-comparison-legend dd",
             "Labels in the page code that tell Google your name, address and prices."
           )

    assert has_element?(view, "#page-comparison-legend dd", "third-party index of links, so it is approximate")
  end

  test "the comparison scrolls inside its own box on a narrow screen", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)
    insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    read_competitor_page(run, niche)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#page-comparison > div.overflow-x-auto > table.w-full")
    assert has_element?(view, "#page-comparison-legend.grid")
  end

  test "a topic I have no page for says so in my row, and nothing more", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)

    insert(:site_scan,
      run: run,
      status: :done,
      facts: %{"matching" => %{"done" => true}, "linking_sites" => %{"checked" => true, "count" => 0}}
    )

    read_competitor_page(run, niche)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#page-comparison-site[data-state=no_page] [data-part=message]",
             ~r/^\s*You have no page about this yet\.\s*$/
           )

    assert has_element?(view, "#page-comparison-site [data-part=linking-sites]", "0")
    refute has_element?(view, "#page-comparison-site [data-part=words]")
  end

  test "my row says why there is nothing of mine to compare yet", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {scan, state, message} <- [
          {nil, "no_scan", "I haven't read your site"},
          {%{status: :scanning, facts: %{}}, "scanning", "I'm still reading your site."},
          {%{status: :failed, facts: %{}}, "failed", "I couldn't read your site"},
          {%{status: :done, facts: %{}}, "not_matched", "I haven't matched your pages to what people look for yet."},
          {%{status: :done, facts: %{"matching" => %{"done" => false, "reason" => "failed"}}}, "not_matched",
           "I haven't matched"}
        ] do
      %{run: run, niche: niche} = existing_site_niche(scope)
      if scan, do: insert(:site_scan, Map.put(scan, :run, run))
      read_competitor_page(run, niche)

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

      assert has_element?(view, "#page-comparison-site[data-state=#{state}] [data-part=message]", message)
      assert has_element?(view, "#page-comparison-site [data-part=linking-sites]", "—")
    end
  end

  test "my row follows the scan: once my pages are read and matched it shows my page, without reloading", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)
    site_scan = insert(:site_scan, run: run, status: :scanning, facts: %{})
    read_competitor_page(run, niche)

    # Research Caps
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    assert has_element?(view, "#page-comparison-site[data-state=scanning]")

    insert(:scanned_page, site_scan: site_scan, cluster_id: niche.id, facts: %{"word_count" => 300})

    site_scan
    |> Ecto.Changeset.change(status: :done, facts: %{"matching" => %{"done" => true}})
    |> Repo.update!()
    |> SiteScans.broadcast_updated()

    assert has_element?(view, "#page-comparison-site[data-state=page] [data-part=words]", "300")
  end

  test "with several pages of mine for a topic, my row shows the first one read and says it is 1 of them", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    insert(:scanned_page,
      site_scan: site_scan,
      position: 2,
      url: "https://strona-testowa.pl/druga",
      cluster_id: niche.id,
      facts: %{"word_count" => 90}
    )

    insert(:scanned_page,
      site_scan: site_scan,
      position: 1,
      url: "https://strona-testowa.pl/pierwsza",
      cluster_id: niche.id,
      facts: %{"word_count" => 300}
    )

    read_competitor_page(run, niche)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    # No page plans
    assert has_element?(view, "#page-comparison-site [data-part=address]", "https://strona-testowa.pl/pierwsza")
    assert has_element?(view, "#page-comparison-site [data-part=note]", "1 of 2 pages about this")
    assert has_element?(view, "#page-comparison-site [data-part=words]", "300")
    assert has_element?(view, "#page-comparison-site [data-part=headings]", "—")
  end

  test "addresses that are not web addresses are shown as text in the comparison, never as links", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    insert(:scanned_page,
      site_scan: site_scan,
      url: "javascript:alert(1)",
      cluster_id: niche.id,
      facts: %{"word_count" => 300}
    )

    price_check = insert(:price_check, run: run, niche: niche, status: :done)

    competitor =
      insert(:competitor_page,
        price_check: price_check,
        url: "javascript:alert(2)",
        read_url: nil,
        outcome: :unreadable
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#page-comparison-site span[data-part=address]", "javascript:alert(1)")
    refute has_element?(view, "#page-comparison-site a")

    row = "#page-comparison-competitor-#{competitor.id}"
    assert has_element?(view, "#{row} span[data-part=domain]", competitor.domain)
    refute has_element?(view, "#{row} a")
    refute has_element?(view, "#competitor-page-#{competitor.id} a")
    assert has_element?(view, "#competitor-page-#{competitor.id} span[data-part=domain]", competitor.domain)
    assert has_element?(view, "#{row} [data-part=note]", "This page could not be opened")
    assert has_element?(view, "#{row} [data-part=words]", "—")
    assert has_element?(view, "#{row} [data-part=structured-data]", "—")
    assert has_element?(view, "#{row} [data-part=states-price]", "—")
    assert has_element?(view, "#{row} [data-part=contact]", "—")
  end

  test "there is no comparison before the Price Check has read a page, nor for a New Idea", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    %{run: run, niche: niche} = existing_site_niche(scope)
    insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    refute has_element?(view, "#page-comparison")

    price_check = insert(:price_check, run: run, niche: niche, status: :checking)
    insert(:competitor_page, price_check: price_check, outcome: :waiting)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    refute has_element?(view, "#page-comparison")

    new_idea = awaiting_choice_run(scope)
    new_idea_niche = niche_with_search(run: new_idea)
    read_competitor_page(new_idea, new_idea_niche)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{new_idea}/results?#{[niche: new_idea_niche.id]}")
    assert has_element?(view, "#competitor-prices-list")
    refute has_element?(view, "#page-comparison")
  end

  test "the opened Niche and its Price Check note show no cost, even with paid requests recorded", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    insert(:api_request, run: run, cost: Decimal.new("0.075"))
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 2, "blog" => 8}))

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(
             view,
             "#check-prices-note",
             ~r/^\s*I'll open the pages of up to #{Regex.escape(to_string(PriceChecks.page_limit()))} businesses like yours from Google's first page and copy the prices they state\.\s*$/
           )

    refute html =~ ~r/cost|\$/i
    refute render(view) =~ ~r/cost|\$/i
  end

  test "for an Existing Site the Price Check note also says it compares the competitors' pages with the site's",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 2, "blog" => 8}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")

    assert has_element?(view, "#check-prices", "Check competitor prices and pages")

    assert has_element?(
             view,
             "#check-prices-note",
             ~r/^\s*I'll open the pages of up to #{Regex.escape(to_string(PriceChecks.page_limit()))} businesses like yours from Google's first page, copy the prices they state and compare their pages with yours\.\s*$/
           )
  end

  test "at the research's price check cap a topic's failed check still runs again", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    insert_list(Billing.offer().price_checks_per_research - 1, :price_check, run: run, status: :done)
    niche = niche_with_search(run: run)
    price_check = insert(:price_check, run: run, niche: niche, status: :failed, error: "No OpenAI API key")
    insert(:competitor_page, price_check: price_check)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    view |> element("#check-prices") |> render_click()

    assert_enqueued(worker: CheckCompetitorPrices, args: %{price_check_id: price_check.id})
    assert has_element?(view, "#competitor-prices-status", "0 of 1 page done")
  end

  test "asking for prices once the research's price checks are used starts nothing and says so", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    price_checks = Billing.offer().price_checks_per_research
    insert_list(price_checks, :price_check, run: run, status: :done)
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"direct_competitor" => 1, "blog" => 9}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}/results?#{[niche: niche.id]}")
    view |> element("#check-prices") |> render_click()

    assert has_element?(
             view,
             "#flash-error",
             "This research's #{price_checks} competitor price checks are used, so I can't check another one"
           )

    assert Repo.get_by(PriceCheck, cluster_id: niche.id) == nil
    refute_enqueued(worker: CheckCompetitorPrices)
  end

  test "no results view says brief, page plan or choose, with or without a stored page", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below) + 30, %{})
    chosen_run = awaiting_choice_run(scope)
    chosen = go_niche(chosen_run, cut_off(:skip_below) + 30, %{status: :chosen})
    insert(:page, run: chosen_run, niche: chosen, status: :ready, brief: build(:brief))
    insert_list(Billing.offer().briefs_per_research, :page, run: run, status: :ready)

    paths = [
      ~p"/app/runs/#{run}/results",
      ~p"/app/runs/#{run}/results?view=topics",
      ~p"/app/runs/#{run}/results?#{[niche: niche.id]}",
      ~p"/app/runs/#{chosen_run}/results",
      ~p"/app/runs/#{chosen_run}/results?view=topics",
      ~p"/app/runs/#{chosen_run}/results?#{[niche: chosen.id]}"
    ]

    for path <- paths do
      {:ok, view, _html} = live(conn, path)

      refute visible_text(view) =~ @brief_word
      refute visible_text(view) =~ ~r/page plans?|choose|hand to whoever/i
      refute page_title(view) =~ @brief_word
      refute has_element?(view, "a[href^='/app/pages'], #nav-pages")
      assert lime_buttons(view) == 0
    end
  end

  test "a stored run at Step 8, writing or failed, opens its results with no page plan", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {run_status, step_status, page_status} <- [{:running, :running, :writing}, {:failed, :failed, :failed}] do
      steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, step_status) |> build_run_steps()
      run = insert(:run, account: scope.account, status: run_status, steps: steps)
      niche = go_niche(run, cut_off(:skip_below), %{status: :chosen})
      insert(:page, run: run, niche: niche, status: page_status, brief: nil)

      for path <- [~p"/app/runs/#{run}/results", ~p"/app/runs/#{run}/results?#{[niche: niche.id]}"] do
        {:ok, view, _html} = live(conn, path)

        assert has_element?(view, "#niche-decision")
        refute has_element?(view, "a[href^='/app/pages']")
        refute visible_text(view) =~ ~r/page plans?|\bbriefs?\b|choose/i
      end
    end
  end

  test "a Niche's page reads neither long list, whichever view it was opened from, while the views that show them read them",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = awaiting_choice_run(scope)
    niche = go_niche(run, cut_off(:skip_below) + 40, %{name: "Nisza z listami"})
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run.id}/results")

    assert list_reads(view, ~p"/app/runs/#{run.id}/results?view=phrases&niche=#{niche.id}") == []
    assert list_reads(view, ~p"/app/runs/#{run.id}/results?view=rejected&niche=#{niche.id}") == []
    assert list_reads(view, ~p"/app/runs/#{run.id}/results?view=phrases") == [:kept_rows]
    assert list_reads(view, ~p"/app/runs/#{run.id}/results?view=rejected") == [:left_out_reasons]
  end

  defp list_reads(view, path) do
    test_pid = self()
    handler = "list-reads-#{inspect(test_pid)}"
    run_phrases_table = RunPhrase.__schema__(:source)

    :telemetry.attach(
      handler,
      [:dirmoon, :repo, :query],
      fn _event, _measurements, metadata, view_pid ->
        if self() == view_pid, do: send(test_pid, {:list_read, metadata})
      end,
      view.pid
    )

    render_patch(view, path)
    :telemetry.detach(handler)
    run_phrases_table |> received_list_reads([]) |> Enum.reverse()
  end

  defp received_list_reads(run_phrases_table, reads) do
    receive do
      {:list_read, %{source: ^run_phrases_table, query: ~s(SELECT r0."id") <> _rest = query, params: params}} ->
        received_list_reads(run_phrases_table, list_read(query, params) ++ reads)

      {:list_read, _other_query} ->
        received_list_reads(run_phrases_table, reads)
    after
      0 -> reads
    end
  end

  defp list_read(query, params) do
    cond do
      query =~ ~s("cluster_id" = $) -> []
      "kept" in params -> [:kept_rows]
      "rejected" in params -> [:left_out_reasons]
      true -> []
    end
  end

  defp visible_text(view), do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()

  defp step_row(run_id, number), do: Repo.get_by!(RunStep, run_id: run_id, number: number)

  defp awaiting_choice_run(%{account: account}, attrs \\ %{}) do
    steps = build_run_steps(Map.new(1..7, &{&1, :done}))
    insert(:run, Map.merge(%{account: account, status: :awaiting_choice, steps: steps}, attrs))
  end

  defp whole_world_run(%{account: account}) do
    steps = build_run_steps(Map.new(1..7, &{&1, :done}))
    insert(:whole_world_run, account: account, status: :awaiting_choice, steps: steps)
  end

  defp go_niche(run, demand, attrs) do
    niche = insert(:niche, Map.put(attrs, :run, run))
    checked = phrase_in_niche(run, niche, %{volume: demand, cpc: nil})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"blog" => 6, "forum" => 4}))
    niche
  end

  defp harder_niche(run, demand, first_page_labels) do
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: demand, cpc: nil})
    if first_page_labels, do: insert(:serp_assessment, run: run, phrase: checked.phrase, labels: first_page_labels)
    niche
  end

  defp existing_site_niche(scope) do
    run = awaiting_choice_run(scope, %{mode: :existing_site, domain: "strona-testowa.pl"})
    %{run: run, niche: niche_with_search(run: run)}
  end

  defp finished_site_scan(run, facts), do: insert(:site_scan, run: run, status: :done, facts: facts)

  defp read_competitor_page(run, niche) do
    price_check = insert(:price_check, run: run, niche: niche, status: :done)
    insert(:competitor_page, price_check: price_check, outcome: :no_prices, facts: comparison_facts(%{}))
  end

  defp comparison_facts(facts) do
    Map.merge(
      %{
        "word_count" => 800,
        "main_heading_count" => 1,
        "sub_heading_count" => 4,
        "structured_data_types" => [],
        "images" => 3,
        "title_length" => 40,
        "ways_to_act" => %{"phone_links" => 2, "email_links" => 1, "forms" => 1, "button_links" => 0}
      },
      facts
    )
  end

  defp niche_with_search(attrs) do
    niche = insert(:niche, attrs)
    insert(:run_phrase, run: niche.run, niche: niche)
    niche
  end

  defp phrase_in_niche(run, niche, metrics) do
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza wyników"))

    insert(:metrics,
      phrase: phrase,
      location_code: Run.market_location_code(run),
      search_volume: metrics.volume,
      cpc: metrics.cpc && Decimal.new(metrics.cpc),
      trend: Map.get(metrics, :trend, [])
    )

    insert(:run_phrase, run: run, phrase: phrase, niche: niche)
  end

  defp monthly_trend(year, volumes) do
    volumes
    |> Enum.with_index(1)
    |> Enum.map(fn {volume, month} -> %{"year" => year, "month" => month, "search_volume" => volume} end)
  end

  defp niche_phrase_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#niche-phrases > [id^=niche-phrases-], #niche-other-phrases > [id^=niche-phrases-]")
    |> LazyHTML.attribute("id")
  end

  defp visible_label_count(view, label) do
    document = view |> render() |> LazyHTML.from_fragment()
    all_text = document |> LazyHTML.query("#results") |> LazyHTML.text()
    screen_reader_text = document |> LazyHTML.query("#results .sr-only") |> Enum.map_join(" ", &LazyHTML.text/1)

    occurrences(all_text, label) - occurrences(screen_reader_text, label)
  end

  defp occurrences(text, label), do: text |> String.split(label) |> length() |> Kernel.-(1)

  defp current_tab_count(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#results-views [aria-current]")
    |> Enum.count()
  end

  defp element_text(view, selector) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.text()
  end

  defp skip_row_text(view, niche) do
    view
    |> element_text("#skip-niche-#{niche.id}")
    |> String.split()
    |> Enum.join(" ")
  end

  defp direct_competitors_on_first_page(run, run_phrase, domains) do
    results =
      domains
      |> Enum.with_index(1)
      |> Enum.map(fn {domain, position} ->
        %{"position" => position, "url" => "https://#{domain}/", "domain" => domain, "title" => nil}
      end)

    insert(:serp_assessment,
      run: run,
      phrase: run_phrase.phrase,
      serp_snapshot: build(:serp_snapshot, phrase: run_phrase.phrase, results: results),
      labels: Enum.map(results, &%{"position" => &1["position"], "page_type" => "direct_competitor"})
    )
  end

  defp fact_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#niche-facts > [id]")
    |> LazyHTML.attribute("id")
  end

  defp lime_buttons(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#results [data-variant=lime]")
    |> Enum.count()
  end

  defp cut_off(key), do: :dirmoon |> Application.fetch_env!(Dirmoon.Niches) |> Keyword.fetch!(key)

  defp labels(counts_by_page_type) do
    counts_by_page_type
    |> Enum.flat_map(fn {page_type, count} -> List.duplicate(page_type, count) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {page_type, position} -> %{"position" => position, "page_type" => page_type} end)
  end
end
