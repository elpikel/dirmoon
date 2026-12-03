defmodule DirmoonWeb.NewResearchLiveTest do
  use DirmoonWeb.ConnCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Phoenix.LiveViewTest

  alias Dirmoon.Accounts.Membership
  alias Dirmoon.Markets
  alias Dirmoon.Repo
  alias Dirmoon.Research
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Run
  alias Dirmoon.SiteScans.SiteScan
  alias Dirmoon.Workers.GenerateSeeds

  test "a signed-in user sees the form with its chips and examples, and the Account's recent runs",
       %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#app-main #new-research h1#new-research-heading.sr-only", "New research")
    refute has_element?(view, "#app-main h1:not(.sr-only)")
    refute has_element?(view, "#app-main", "Describe the business.")
    refute has_element?(view, "#app-main", "Does anyone search for your idea?")
    assert has_element?(view, "#research-form #research-description")
    assert has_element?(view, "#research-form label[for=research-description]", "Your business or idea")

    assert has_element?(
             view,
             "#research-country-listbox [role=option][data-value='#{market.country.country_code}']",
             market.country.name
           )

    assert has_element?(
             view,
             "#research-language-listbox [role=option][data-value='#{market.language.language_code}']",
             market.language.name
           )

    assert has_element?(view, "#research-city[placeholder='Any city']")
    assert has_element?(view, "#start-research[type=submit][data-variant=lime]", "Start research")
    assert has_element?(view, "#example-prompt-1")
    assert has_element?(view, "#example-prompt-2")
    assert has_element?(view, "#example-prompt-3")
    assert has_element?(view, "#recent-runs-column #recent-runs")
    assert has_element?(view, "#app-context", "/ new research")
  end

  test "the country choices start with the whole world, then list the stored countries and languages by name", %{
    conn: conn
  } do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    zambia = insert(:market_country, name: "Zambia")
    albania = insert(:market_country, name: "Albania")
    swahili = insert(:market_language, name: "Swahili")
    arabic = insert(:market_language, name: "Arabic")

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    document = view |> render() |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("#research-country-listbox [role=option]") |> LazyHTML.attribute("data-value") ==
             ["", albania.country_code, zambia.country_code]

    assert has_element?(view, "#research-country-option-0", "Whole world")

    assert document |> LazyHTML.query("#research-language-listbox [role=option]") |> LazyHTML.attribute("data-value") ==
             [arabic.language_code, swahili.language_code]

    assert has_element?(view, "label[for=research-country]", "Country")
    assert has_element?(view, "label[for=research-language]", "Language people search in")
  end

  test "a first run starts in the United States, in English", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    insert(:market_country, country_code: "US", location_code: 2840, name: "United States")
    insert(:market_country, name: "Albania")
    insert(:market_language, language_code: "en", name: "English")
    insert(:market_language, name: "Arabic")

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-value[name='run[country_code]'][value=US]")
    assert has_element?(view, "#research-country[value='United States']")
    assert has_element?(view, "#research-country-listbox [role=option][data-value=US][aria-selected=true]")
    assert has_element?(view, "#research-language-value[name='run[language_code]'][value=en]")
    assert has_element?(view, "#research-language[value=English]")
    assert has_element?(view, "#research-language-listbox [role=option][data-value=en][aria-selected=true]")
    assert has_element?(view, "#research-language-hint", "I'll look for searches in English")
  end

  test "a country is also found by its other names, such as England for the United Kingdom", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    insert(:market_country, country_code: "GB", name: "United Kingdom")
    plain = insert(:market_country, country_code: "T-plain")
    insert(:market_language, language_code: "en", name: "English")

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-listbox [role=option][data-value=GB][data-also*='England']")
    assert has_element?(view, "#research-country-listbox [role=option][data-value='#{plain.country_code}']")
    refute has_element?(view, "#research-country-listbox [role=option][data-value='#{plain.country_code}'][data-also]")
  end

  test "the market of the Account's latest run is chosen to start with", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    older = %{country: insert(:market_country), language: insert(:market_language)}
    latest = %{country: insert(:market_country), language: insert(:market_language)}

    insert(:run,
      account: scope.account,
      country_code: older.country.country_code,
      language_code: older.language.language_code,
      inserted_at: ~U[2026-11-01 10:00:00Z]
    )

    insert(:run,
      account: scope.account,
      country_code: latest.country.country_code,
      language_code: latest.language.language_code,
      inserted_at: ~U[2026-11-02 10:00:00Z]
    )

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-value[value='#{latest.country.country_code}']")
    assert has_element?(view, "#research-country[value='#{latest.country.name}']")
    assert has_element?(view, "#research-language-value[value='#{latest.language.language_code}']")
    assert has_element?(view, "#research-language[value='#{latest.language.name}']")
  end

  test "a latest run's country or language no longer in the stored lists shows as its code", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    insert(:run, account: scope.account, country_code: "T-gone", language_code: "x-gone")

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-value[value=T-gone]")
    assert has_element?(view, "#research-country[value=T-gone]")
    refute has_element?(view, "#research-country-listbox [aria-selected=true]")
    assert has_element?(view, "#research-language[value=x-gone]")
    assert has_element?(view, "#research-language-hint", "I'll look for searches in the language you pick")
  end

  test "a latest run for the whole world makes the whole world the starting choice, with its hint and no city", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    insert(:market_country, country_code: Markets.first_page_country_code(), name: "United States")
    language = insert(:market_language)
    insert(:whole_world_run, account: scope.account, language_code: language.language_code)

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-value[value='']")
    assert has_element?(view, "#research-country[value='Whole world']")
    assert has_element?(view, "#research-country-listbox [role=option][data-value=''][aria-selected=true]")
    assert has_element?(view, "#research-language-value[value='#{language.language_code}']")
    assert has_element?(view, "#research-world-hint")
    refute has_element?(view, "#research-city")
  end

  test "choosing the whole world says searches are counted worldwide and from where Google's first page is read", %{
    conn: conn
  } do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    insert(:market_country, country_code: Markets.first_page_country_code(), name: "United States")
    insert(:market_language, language_code: "en", name: "English")
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    refute has_element?(view, "#research-world-hint")
    assert has_element?(view, "#research-city")

    view |> element("#research-form") |> render_change(%{"run" => %{"country_code" => ""}})

    assert view |> element("#research-world-hint") |> render() |> LazyHTML.from_fragment() |> LazyHTML.text() =~
             "Whole world. I'll count searches worldwide. Google shows different results in each country, " <>
               "so I'll look at the first 10 results Google shows people in the United States."

    refute has_element?(view, "#research-city")

    view |> element("#research-form") |> render_change(%{"run" => %{"country_code" => "US"}})

    refute has_element?(view, "#research-world-hint")
    assert has_element?(view, "#research-city")
  end

  test "with the whole world chosen, a city typed or crafted is dropped and the research starts worldwide", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    first_page_country = insert(:market_country, country_code: Markets.first_page_country_code())
    language = insert(:market_language)
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    result =
      view
      |> element("#research-form")
      |> render_submit(%{
        "run" => %{
          "description" => "Kayak rental by the lake, guided river trips",
          "country_code" => "",
          "language_code" => language.language_code,
          "city" => "Olsztyn"
        }
      })

    assert {:error, {:live_redirect, %{to: "/app/runs/" <> run_id}}} = result

    run = Repo.get!(Run, run_id)
    assert run.account_id == scope.account.id
    assert %Run{country_code: nil, country_name: nil, location_code: nil, city: nil} = run
    assert run.first_page_country_code == first_page_country.country_code
    assert run.language_code == language.language_code
  end

  test "with the first-page country missing from the stored list, the whole world names its code and starts no run",
       %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{"country_code" => ""})})

    assert has_element?(view, "#research-world-hint", "Google shows people in #{Markets.first_page_country_code()}.")
    assert has_element?(view, "#research-country-picker[data-invalid]", "can't be the whole world now")
    assert Repo.aggregate(Run, :count) == 0
  end

  test "the country and language pickers are comboboxes over a list of options, closed to start with", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    for id <- ~w(research-country research-language) do
      assert has_element?(
               view,
               "##{id}-picker ##{id}[type=text][role=combobox][aria-expanded=false][aria-controls=#{id}-listbox]"
             )

      refute has_element?(view, "##{id}[name]")
      assert has_element?(view, "##{id}-picker [data-part=popup][hidden] ul##{id}-listbox[role=listbox]")
      assert has_element?(view, "##{id}-picker [phx-update=ignore] ##{id}")
    end
  end

  test "choosing a country and a language in the pickers changes the form's Market and starts the research there",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    chosen = %{country: insert(:market_country), language: insert(:market_language)}
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_change(%{
      "_target" => ["run", "country_code"],
      "run" => %{"country_code" => chosen.country.country_code, "language_code" => chosen.language.language_code}
    })

    assert has_element?(view, "#research-country-value[value='#{chosen.country.country_code}']")
    assert has_element?(view, "#research-language-value[value='#{chosen.language.language_code}']")
    assert has_element?(view, "#research-language-hint", "I'll look for searches in #{chosen.language.name}")

    {:error, {:live_redirect, _redirect}} =
      view
      |> form("#research-form", %{"run" => %{"description" => "Hotel dla psów w Gdańsku."}})
      |> render_submit()

    assert [%Run{country_code: country_code, language_code: language_code}] = Research.list_runs(scope)
    assert country_code == chosen.country.country_code
    assert language_code == chosen.language.language_code
  end

  test "with no stored countries and DataForSEO not configured, I say so and can't start a run", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    Mox.stub(Dirmoon.DataForSEOMock, :countries, fn -> {:error, :data_for_seo_not_configured} end)

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#markets-unavailable", "the Google search data provider (DataForSEO) isn't configured")
    refute has_element?(view, "#research-country")
    refute has_element?(view, "#research-language")
    refute has_element?(view, "#research-language-hint")
    assert has_element?(view, "#start-research[disabled]")
  end

  test "with no stored languages and DataForSEO unreachable, I say I couldn't load them", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    insert(:market_country)
    Mox.stub(Dirmoon.DataForSEOMock, :languages, fn -> {:error, "DataForSEO: HTTP 502"} end)

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#markets-unavailable", "I couldn't load the countries and languages")
    refute has_element?(view, "#research-language")
    assert has_element?(view, "#start-research[disabled]")
  end

  test "a country or language that isn't in the stored lists shows its error and starts no run", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{
      "run" => %{
        "description" => "Szkoła pływania dla dorosłych",
        "country_code" => "T-unknown",
        "language_code" => "x-unknown"
      }
    })

    assert has_element?(view, "#research-country-picker[data-invalid]", "is not available")
    assert has_element?(view, "#research-language-picker[data-invalid]", "is not available")

    assert has_element?(
             view,
             "#research-country-picker[data-error-id=research-country-error] #research-country-error",
             "is not available"
           )

    assert Research.list_runs(scope) == []
    refute_enqueued(worker: GenerateSeeds)
  end

  test "the prompt box is a gray card with no lime edge, and the lime start button is its one accent", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-form #research-prompt-box.bg-app-raised.border-app-line-strong")
    refute has_element?(view, "#research-prompt-box.shadow-prompt")
    refute has_element?(view, "#research-prompt-box.bg-white")
    assert has_element?(view, "#research-description.text-on-app.bg-transparent")
    assert has_element?(view, "#start-research.bg-accent")
  end

  test "each field of the row has a visible label above it that names its control", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-country-picker > label[for=research-country]:not(.sr-only)", "Country")
    assert has_element?(view, "#research-city-field > label[for=research-city]:not(.sr-only)", "City (optional)")

    assert has_element?(
             view,
             "#research-language-picker > label[for=research-language]:not(.sr-only)",
             "Language people search in"
           )

    refute has_element?(view, "#research-fields label.sr-only")
  end

  test "the country, city and language fields sit in one grid, in that order", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-form #research-fields.grid")

    assert view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#research-fields > *")
           |> LazyHTML.attribute("id") ==
             ["research-country-picker", "research-city-field", "research-language-picker"]
  end

  test "the fields are white, outlined and as round as the buttons, not gray pills", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    for id <- ~w(research-country research-city research-language) do
      assert has_element?(view, "##{id}.bg-app-field.border-app-line.rounded-control.min-h-target-min")
      refute has_element?(view, "##{id}.bg-app-selected")
      refute has_element?(view, "##{id}.rounded-pill")
    end
  end

  test "with the whole world chosen the city field is left out and the hint sits under the fields, before the start button",
       %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view |> element("#research-form") |> render_change(%{"run" => %{"country_code" => ""}})

    document = view |> render() |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("#research-fields > *") |> LazyHTML.attribute("id") ==
             ["research-country-picker", "research-language-picker"]

    assert document
           |> LazyHTML.query(
             "#research-form #research-fields, #research-form #research-world-hint, #research-form #research-actions"
           )
           |> LazyHTML.attribute("id") == ["research-fields", "research-world-hint", "research-actions"]
  end

  test "the start button has its own line after the fields", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-form #research-actions #start-research")
    refute has_element?(view, "#research-fields #start-research")

    assert view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#research-form #research-fields, #research-form #research-actions")
           |> LazyHTML.attribute("id") == ["research-fields", "research-actions"]
  end

  test "the screen has no marketing: no hero, no pitch and no how it works", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, html} = live(conn, ~p"/app/research/new")

    refute has_element?(view, "#how-it-works")
    refute has_element?(view, "#landing-hero")
    refute has_element?(view, "[data-layout=landing]")
    refute has_element?(view, "h1", "Validate your business idea")
    refute html =~ "Before you build it"
  end

  test "the nav marks Nowy research as the current page", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#app-nav #nav-new-research[aria-current=page]", "New research")
    refute has_element?(view, "#app-nav #nav-runs[aria-current]")
    refute has_element?(view, "#app-nav #nav-pages[aria-current]")
  end

  test "the recent runs are the Account's five newest, newest first, with status and date", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    runs =
      for day <- 1..6 do
        insert(:run,
          account: scope.account,
          description: "Research numer #{day}. Opis testowy.",
          status: :stopped,
          inserted_at: DateTime.new!(Date.new!(2026, 11, day), ~T[10:00:00], "Etc/UTC")
        )
      end

    foreign_run = insert(:run, inserted_at: ~U[2026-11-30 10:00:00Z])
    [oldest | listed_oldest_first] = runs

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    listed_ids =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#recent-runs > li[data-status]")
      |> LazyHTML.attribute("id")

    assert listed_ids == listed_oldest_first |> Enum.reverse() |> Enum.map(&"recent-run-#{&1.id}")
    refute has_element?(view, "#recent-run-#{oldest.id}")
    refute has_element?(view, "#recent-run-#{foreign_run.id}")

    newest = List.last(runs)
    assert has_element?(view, "#recent-run-#{newest.id}", "Research numer 6")
    assert has_element?(view, "#recent-run-#{newest.id}-status", "Stopped")
    assert has_element?(view, "#recent-run-#{newest.id}", "6 Nov 2026")
    assert has_element?(view, "#all-runs-link[href='/app/runs']", "All results")
  end

  test "a recent run links to its screen, or to its results once they are ready", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    steps_through_recommendations = Map.new(1..7, &{&1, :done})
    running = insert(:run, account: scope.account, status: :running, steps: build_run_steps(%{1 => :running}))

    awaiting_choice =
      insert(:run,
        account: scope.account,
        status: :awaiting_choice,
        steps: build_run_steps(steps_through_recommendations)
      )

    failed = insert(:run, account: scope.account, status: :failed, steps: build_run_steps(%{1 => :failed}))

    stopped =
      insert(:run, account: scope.account, status: :stopped, steps: build_run_steps(steps_through_recommendations))

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#recent-run-#{running.id} a[href='/app/runs/#{running.id}']")
    assert has_element?(view, "#recent-run-#{running.id}-status", "In progress")
    assert has_element?(view, "#recent-run-#{awaiting_choice.id} a[href='/app/runs/#{awaiting_choice.id}/results']")
    assert has_element?(view, "#recent-run-#{awaiting_choice.id}-status", "Done")
    assert has_element?(view, "#recent-run-#{failed.id} a[href='/app/runs/#{failed.id}']")
    assert has_element?(view, "#recent-run-#{failed.id}-status", "Failed")
    assert has_element?(view, "#recent-run-#{stopped.id} a[href='/app/runs/#{stopped.id}/results']")
    assert has_element?(view, "#recent-run-#{stopped.id}-status", "Stopped")
  end

  test "with no runs yet the recent runs invite a first description", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    insert(:run)

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(
             view,
             "#recent-runs #recent-runs-empty",
             "No research yet. Start with the description on the left."
           )

    refute has_element?(view, "#recent-runs > li[data-status]")
  end

  test "the status row speaks of a new idea by default", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(
             view,
             "#app-status #new-research-status-line",
             "I'll research your business idea, so you can decide with confidence."
           )

    refute has_element?(view, "#app-status #new-research-status-line", "Describe the business")
    refute has_element?(view, "#app-status #new-research-status-line", "what people really type into Google")
  end

  test "every input on the form has a label", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    for id <- ~w(research-description research-country research-language research-city) do
      assert has_element?(view, "label[for=#{id}]")
    end
  end

  test "a crafted existing site mode in a form change keeps the new idea's status row", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_change(%{"run" => %{"mode" => "existing_site", "domain" => "hotel-testowy.example"}})

    assert has_element?(
             view,
             "#new-research-status-line",
             "I'll research your business idea, so you can decide with confidence."
           )

    refute has_element?(view, "#research-domain")
  end

  test "the new research screen shows no cost, before or after a change, even with paid requests recorded", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account)
    insert(:api_request, run: run, cost: Decimal.new("0.075"))
    store_market_lists()

    {:ok, view, html} = live(conn, ~p"/app/research/new")
    changed_html = view |> element("#research-form") |> render_change(%{"run" => %{"city" => "Gdańsk"}})

    assert has_element?(view, "#recent-run-#{run.id}")
    refute has_element?(view, "#estimated-cost")
    refute html =~ ~r/cost|\$/i
    refute changed_html =~ ~r/cost|\$/i
  end

  test "clicking an example prompt fills the textarea with it", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view |> element("#example-prompt-2") |> render_click()

    assert has_element?(view, "#research-description", "Bike repair that comes to the customer")
  end

  test "clicking an example prompt keeps the other field values", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_change(%{"run" => %{"description" => "", "city" => "Gdańsk"}})

    view |> element("#example-prompt-1") |> render_click()

    assert has_element?(view, "#research-description", "A coffee roastery that ships")
    assert has_element?(view, "#research-city[value='Gdańsk']")
  end

  test "a crafted example number that names no example leaves the description as it is", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    view |> element("#research-form") |> render_change(%{"run" => %{"description" => "Mój własny opis"}})

    for number <- ["0", "99", "dwa", "1.5"] do
      render_hook(view, "use_example", %{"number" => number})
    end

    assert has_element?(view, "#research-description", "Mój własny opis")
  end

  test "a valid submit starts a run in the user's Account and goes to its run screen", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    country_code = market.country.country_code

    Mox.expect(Dirmoon.DataForSEOMock, :cities_named, 1, fn %{city: "olsztyn", country_code: ^country_code} ->
      {:ok, [%{location_code: 9_990_811, name: "Olsztyn,Warmian-Masurian Voivodeship,Poland"}]}
    end)

    result =
      view
      |> element("#research-form")
      |> render_submit(%{
        "run" => %{
          "description" => "Wypożyczalnia kajaków nad jeziorem, spływy z przewodnikiem",
          "country_code" => market.country.country_code,
          "language_code" => market.language.language_code,
          "city" => " olsztyn "
        }
      })

    assert {:error, {:live_redirect, %{to: "/app/runs/" <> run_id = run_path}}} = result

    run = Repo.get!(Run, run_id)
    assert run_path == ~p"/app/runs/#{run}"
    assert run.account_id == scope.account.id
    assert run.description == "Wypożyczalnia kajaków nad jeziorem, spływy z przewodnikiem"
    assert run.city == "Olsztyn"
    assert run.city_location_code == 9_990_811
    assert run.country_code == market.country.country_code
    assert run.country_name == market.country.name
    assert run.language_code == market.language.language_code
    assert run.language_name == market.language.name
    assert run.mode == :new_idea
    assert run.domain == nil
    assert_enqueued(worker: GenerateSeeds, args: %{run_id: run.id})
  end

  test "a blank description shows its error and starts no run", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{
      "run" => %{"description" => "  ", "country_code" => market.country.country_code}
    })

    assert has_element?(view, "#research-description-field", "can't be blank")
    assert Research.list_runs(scope) == []
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a crafted priority_services param changes nothing: the form validates and starts the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    crafted_params = new_idea_params(market, %{"priority_services" => ["strzyżenie", "koloryzacja"]})

    view |> element("#research-form") |> render_change(%{"run" => crafted_params})

    {:error, {:live_redirect, _redirect}} =
      view
      |> element("#research-form")
      |> render_submit(%{"run" => crafted_params})

    assert [%Run{status: :running}] = Research.list_runs(scope)
  end

  test "a paid request sent in the form's params is never recorded on the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    injected = %{
      "service" => "llm",
      "operation" => "describe_site",
      "request" => %{"prompt" => "x"},
      "response" => %{"description" => "x"},
      "cost" => "999"
    }

    {:error, {:live_redirect, _redirect}} =
      view
      |> element("#research-form")
      |> render_submit(%{
        "run" =>
          Map.merge(new_idea_params(market, %{"description" => "Hotel dla psów."}), %{
            "ledger_entries" => %{"0" => injected},
            "api_requests" => %{"0" => injected}
          }),
        "ledger_entries" => %{"0" => injected}
      })

    assert [run] = Research.list_runs(scope)
    assert Repo.all(ApiRequest) == []
    assert Decimal.equal?(Research.run_cost(run), Decimal.new(0))
  end

  test "the form asks for no website: no mode choice, no domain field and no + Domain chip", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()
    {:ok, view, html} = live(conn, ~p"/app/research/new")

    refute has_element?(view, "#research-mode")
    refute has_element?(view, "#research-domain")
    refute has_element?(view, "#show-domain")
    refute has_element?(view, "#read-site")
    refute html =~ "Read my site"
  end

  test "the old existing site link shows the plain form", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new?mode=existing_site")

    assert has_element?(view, "#research-form #research-description")
    refute has_element?(view, "#research-mode")
    refute has_element?(view, "#research-domain")
    refute has_element?(view, "#research-description-hint")

    assert has_element?(
             view,
             "#new-research-status-line",
             "I'll research your business idea, so you can decide with confidence."
           )
  end

  test "a crafted existing site mode in the submitted form still starts a New Idea", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    {:error, {:live_redirect, _redirect}} =
      view
      |> element("#research-form")
      |> render_submit(%{"run" => new_idea_params(market, %{"mode" => "existing_site"})})

    assert [%Run{mode: :new_idea, domain: nil, status: :running} = run] = Research.list_runs(scope)
    refute Repo.get_by(SiteScan, run_id: run.id)
  end

  test "a crafted domain in the submitted form is not stored on the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    {:error, {:live_redirect, _redirect}} =
      view
      |> element("#research-form")
      |> render_submit(%{
        "run" => new_idea_params(market, %{"domain" => "hotel-testowy.example"})
      })

    assert [%Run{mode: :new_idea, domain: nil}] = Research.list_runs(scope)
  end

  test "a signed-out visitor is sent to sign in", %{conn: conn} do
    assert {:error, {:redirect, %{to: path}}} = live(conn, ~p"/app/research/new")

    assert path == ~p"/users/log-in"
  end

  test "/app sends a signed-in user to the new research screen", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    conn = get(conn, ~p"/app")

    assert redirected_to(conn) == ~p"/app/research/new"
  end

  test "the status row says how many researches are left", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account, researches: 3, valid_until: days_from_now(20))
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#app-status #app-note", "3 researches left")
    assert has_element?(view, "#research-actions #start-research[type=submit][data-variant=lime]")
    refute has_element?(view, "#no-researches-left")
    refute has_element?(view, "#buy-research")
  end

  test "with one research left the status row says so in the singular", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:allowance, account: account, researches: 1)
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#app-note", "1 research left")
  end

  test "an Account with Unpaid Access sees no count of researches left", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    refute has_element?(view, "#app-note")
    assert has_element?(view, "#research-actions #start-research[type=submit][data-variant=lime]")
    refute has_element?(view, "#no-researches-left")
    refute has_element?(view, "#buy-research")
  end

  test "with no research left the action line says so and its one lime button buys a research, with no start button",
       %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)
    store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    assert has_element?(view, "#research-actions #no-researches-left", "You have no research left.")
    assert has_element?(view, "#research-actions #no-researches-left .hero-exclamation-circle")
    assert has_element?(view, "#research-actions a#buy-research[data-variant=lime]", "Buy a research to start")

    assert view |> element("#buy-research") |> render() |> LazyHTML.from_fragment() |> LazyHTML.attribute("href") == [
             ~p"/app/billing"
           ]

    refute has_element?(view, "#start-research")
    refute has_element?(view, "#research-form [type=submit]")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#no-researches-left") |> Enum.count() == 1
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("[data-variant=lime]") |> Enum.count() == 1
    refute has_element?(view, "#app-note")
  end

  test "a city name several places share is asked about, and the research starts in the one picked", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    Mox.expect(Dirmoon.DataForSEOMock, :cities_named, 1, fn %{city: "Portland"} ->
      {:ok,
       [
         %{location_code: 1_024_543, name: "Portland,Oregon,United States"},
         %{location_code: 1_018_687, name: "Portland,Maine,United States"}
       ]}
    end)

    params = new_idea_params(market, %{"city" => "Portland"})
    view |> element("#research-form") |> render_submit(%{"run" => params})

    assert Repo.aggregate(Run, :count) == 0
    assert has_element?(view, "#research-city-matches #research-city-matches-label[role=status]")
    assert has_element?(view, "#research-city-matches button#research-city-match-1018687", "Portland, Maine")
    assert has_element?(view, "#research-city-matches button#research-city-match-1024543", "Portland, Oregon")
    refute has_element?(view, "#research-city-problem")

    view |> element("#example-prompt-1") |> render_click()
    assert has_element?(view, "#research-city-matches")

    render_click(view, "choose_city", %{"code" => "1"})
    assert has_element?(view, "#research-city-matches")

    view |> element("#research-city-match-1024543") |> render_click()

    refute has_element?(view, "#research-city-matches")
    assert has_element?(view, "#research-city[value='Portland, Oregon']")

    result =
      view
      |> element("#research-form")
      |> render_submit(%{"run" => %{params | "city" => "Portland, Oregon"}})

    assert {:error, {:live_redirect, %{to: "/app/runs/" <> run_id}}} = result
    assert %Run{city: "Portland, Oregon", city_location_code: 1_024_543} = Repo.get!(Run, run_id)
  end

  test "a city picked is forgotten once another city is typed or another country chosen", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    params = new_idea_params(market, %{"city" => "Portland"})

    Mox.expect(Dirmoon.DataForSEOMock, :cities_named, 2, fn
      %{city: "Portland"} ->
        {:ok,
         [
           %{location_code: 1_024_543, name: "Portland,Oregon,United States"},
           %{location_code: 1_018_687, name: "Portland,Maine,United States"}
         ]}

      %{city: "Portland, Oregon"} ->
        {:ok, [%{location_code: 1_024_543, name: "Portland,Oregon,United States"}]}
    end)

    view |> element("#research-form") |> render_submit(%{"run" => params})
    view |> element("#research-city-match-1018687") |> render_click()
    view |> element("#research-form") |> render_change(%{"run" => %{params | "city" => "Portland, Oregon"}})

    result =
      view
      |> element("#research-form")
      |> render_submit(%{"run" => %{params | "city" => "Portland, Oregon"}})

    assert {:error, {:live_redirect, %{to: "/app/runs/" <> run_id}}} = result
    assert %Run{city: "Portland", city_location_code: 1_024_543} = Repo.get!(Run, run_id)
  end

  test "a city no place in the country has, or one that couldn't be checked, starts nothing and says so", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    params = new_idea_params(market, %{"city" => "Portlnad"})

    Mox.expect(Dirmoon.DataForSEOMock, :cities_named, 1, fn %{city: "Portlnad"} -> {:ok, []} end)
    view |> element("#research-form") |> render_submit(%{"run" => params})

    assert has_element?(view, "#research-city-problem[role=alert]", "I can't find a city with this name")
    refute has_element?(view, "#research-city-matches")

    view |> element("#research-form") |> render_change(%{"run" => %{params | "city" => "Portland"}})
    refute has_element?(view, "#research-city-problem")

    Mox.expect(Dirmoon.DataForSEOMock, :cities_named, 1, fn %{city: "Portland"} -> {:error, "DataForSEO: HTTP 502"} end)
    view |> element("#research-form") |> render_submit(%{"run" => %{params | "city" => "Portland"}})

    assert has_element?(view, "#research-city-problem[role=alert]", "I couldn't check the city just now")
    refute render(view) =~ "HTTP 502"
    assert Repo.aggregate(Run, :count) == 0
  end

  test "a form that can't start anyway doesn't look its city up", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{"city" => "Portland", "description" => ""})})

    assert Repo.aggregate(Run, :count) == 0
    refute has_element?(view, "#research-city-matches")
    refute has_element?(view, "#research-city-problem")
  end

  test "with no research left the form stays fillable", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)
    market = store_market_lists()

    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_change(%{"run" => new_idea_params(market, %{"city" => "Gdańsk"})})

    assert has_element?(view, "#research-description:not([disabled])", "Hotel dla psów w Gdańsku.")
    assert has_element?(view, "#research-city[value='Gdańsk']:not([disabled])")
    assert has_element?(view, "#research-country:not([disabled])")
    assert has_element?(view, "#research-language:not([disabled])")
  end

  test "a submit crafted with no research left starts no run and still says there is none left", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{"city" => "Portland"})})

    assert has_element?(view, "#research-actions #no-researches-left", "You have no research left.")
    assert has_element?(view, "#research-actions a#buy-research")
    refute has_element?(view, "#start-research")
    assert Repo.aggregate(Run, :count) == 0
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a submit with only an ended Bundle holding unused researches starts no run", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account, valid_from: days_from_now(-200), valid_until: days_from_now(-1))
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{})})

    assert has_element?(view, "#research-actions #no-researches-left", "You have no research left.")
    assert Repo.aggregate(Run, :count) == 0
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a submit never spends another Account's Bundle", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)
    other_bundle = insert(:bundle_allowance, account: insert(:account, unpaid_access: false))
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{})})

    assert has_element?(view, "#research-actions #no-researches-left", "You have no research left.")
    assert Repo.aggregate(Run, :count) == 0
    assert Repo.preload(other_bundle, :runs, force: true).runs == []
  end

  test "spending the last research elsewhere turns the start button into the buy button on the next start",
       %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    allowance = insert(:allowance, account: account, researches: 1)
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")
    assert has_element?(view, "#start-research")
    insert(:run, account: account, allowance: allowance)

    view
    |> element("#research-form")
    |> render_submit(%{"run" => new_idea_params(market, %{})})

    assert has_element?(view, "#research-actions #no-researches-left", "You have no research left.")
    assert has_element?(view, "#research-actions a#buy-research[href='/app/billing']")
    refute has_element?(view, "#start-research")
    refute has_element?(view, "#app-note")
    assert Repo.aggregate(Run, :count) == 1
    refute_enqueued(worker: GenerateSeeds)
  end

  test "starting a research with one research left starts the run and spends that research", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    allowance = insert(:allowance, account: account, researches: 1)
    market = store_market_lists()
    {:ok, view, _html} = live(conn, ~p"/app/research/new")

    result =
      view
      |> element("#research-form")
      |> render_submit(%{
        "run" => %{
          "description" => "Wypożyczalnia kajaków nad jeziorem",
          "country_code" => market.country.country_code,
          "language_code" => market.language.language_code
        }
      })

    assert {:error, {:live_redirect, %{to: "/app/runs/" <> run_id}}} = result
    assert Repo.get!(Run, run_id).allowance_id == allowance.id
  end

  defp log_in_paying_user(conn) do
    account = insert(:account, unpaid_access: false)
    user = insert(:user, memberships: [%Membership{account: account}])
    %{conn: log_in_user(conn, user), account: account}
  end

  defp days_from_now(days), do: :second |> DateTime.utc_now() |> DateTime.shift(day: days)

  defp new_idea_params(market, params) do
    Map.merge(
      %{
        "description" => "Hotel dla psów w Gdańsku.",
        "country_code" => market.country.country_code,
        "language_code" => market.language.language_code
      },
      params
    )
  end

  defp store_market_lists do
    %{country: insert(:market_country), language: insert(:market_language)}
  end
end
