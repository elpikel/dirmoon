defmodule DirmoonWeb.Results.ReportTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.Niches
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research.Run
  alias DirmoonWeb.Results.Report
  alias DirmoonWeb.RunDisplay

  test "a research whose results are ready gives every view's data: the answer, the ranked lists and the counts" do
    run = ready_run()
    skip_below = Niches.skip_cut_off(:country)
    go = niche_with_phrase(run, %{volume: skip_below + 500, labels: labels(%{"blog" => 10})})
    runner_up = niche_with_phrase(run, %{volume: skip_below + 100, labels: labels(%{"blog" => 10})})
    skip = niche_with_phrase(run, %{volume: 1, labels: nil})
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")

    report = Report.build(run)

    assert report.ready?
    assert %{band: _band} = report.answer
    assert Enum.map(report.niches_on_offer, & &1.niche.id) == [go.id, runner_up.id, skip.id]
    assert report.start_here_id == go.id
    assert report.start_here.niche.id == go.id
    assert Enum.map(report.runners_up, & &1.niche.id) == [runner_up.id]
    assert Enum.map(report.skip_niches, & &1.niche.id) == [skip.id]
    assert Enum.map(report.summaries, & &1.site_page) == [:unknown, :unknown, :unknown]
    assert report.counts == %{niches: 3, kept: 3, left_out: 1}
    assert [%{reason: "Looks for a named roastery.", run_phrases: [_left_out]}] = report.left_out_reasons
    assert [%{figures: figures, note: note, quick_win?: false} | _more] = report.kept_rows
    assert figures =~ ~r/^typed .+ times a month · ad click price: no ads$/
    assert note =~ ~r/^Part of “/
  end

  test "a research whose results aren't ready has no answer yet" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))

    report = Report.build(run)

    refute report.ready?
    assert report.answer == nil
    assert report.niches_on_offer == []
  end

  test "the long lists are read only when asked for" do
    run = ready_run()
    niche_with_phrase(run, %{volume: 300, labels: nil})
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")

    assert %{kept_rows: [], left_out_reasons: []} = Report.build(run, [])
    assert %{kept_rows: [_row], left_out_reasons: []} = Report.build(run, [:kept_rows])
    assert %{kept_rows: [], left_out_reasons: [_reason]} = Report.build(run, [:left_out_reasons])
  end

  test "a report built without the long lists gets the ones named later, keeping the others as they were" do
    run = ready_run()
    niche_with_phrase(run, %{volume: 300, labels: nil})
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
    with_rows = run |> Report.build([]) |> Report.put_lists(run, [:kept_rows])

    assert %{kept_rows: [_row], left_out_reasons: []} = with_rows
    assert %{kept_rows: [_row], left_out_reasons: [_reason]} = Report.put_lists(with_rows, run, [:left_out_reasons])
  end

  test "a search with no figures and no Niche says so in words" do
    run = ready_run()
    unmeasured = insert(:run_phrase, run: run)

    %{kept_rows: rows} = Report.build(run, [:kept_rows])

    assert %{figures: "too few searches to measure · ad click price: no ads", note: nil} =
             Enum.find(rows, &(&1.id == unmeasured.id))
  end

  test "a run judged on its city says how often each search is typed in the country and in the city" do
    run = ready_run(%{city: "Płock", city_location_code: 9_990_701})
    niche = niche_with_phrase(run, %{volume: 2_900, labels: nil})
    counted = RunPhrase |> Repo.get_by!(run_id: run.id, cluster_id: niche.id) |> Repo.preload(:phrase)
    insert(:metrics, phrase: counted.phrase, location_code: run.city_location_code, search_volume: 5, cpc: nil)
    uncounted = insert(:run_phrase, run: run)
    country = RunDisplay.place_phrase(:country, run)

    %{kept_rows: rows} = Report.build(run, [:kept_rows])

    assert Enum.find(rows, &(&1.id == counted.id)).figures ==
             "typed 2,900 times a month #{country}, 5 in Płock · ad click price: no ads"

    assert Enum.find(rows, &(&1.id == uncounted.id)).figures ==
             "too few searches to measure #{country}, too few to measure in Płock · ad click price: no ads"
  end

  test "a city run with no city figures is judged on its country, and its rows say one count" do
    run = ready_run(%{city: "Płock", city_location_code: 9_990_702})
    niche_with_phrase(run, %{volume: 2_900, labels: nil})

    assert %{kept_rows: [%{figures: "typed 2,900 times a month · ad click price: no ads"}]} =
             Report.build(run, [:kept_rows])
  end

  test "an Existing Site run's rows say where the site shows up, and its summaries name the site's page" do
    run = ready_run(%{mode: :existing_site, domain: "strona-testowa.example"})
    niche = niche_with_phrase(run, %{volume: 300, labels: nil})
    ranked = Repo.get_by!(RunPhrase, run_id: run.id, cluster_id: niche.id)
    ranked |> Ecto.Changeset.change(current_position: Decimal.new("12.0")) |> Repo.update!()
    unranked = insert(:run_phrase, run: run, niche: niche)
    site_scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    insert(:scanned_page,
      site_scan: site_scan,
      url: "https://strona-testowa.example/kawa",
      cluster_id: niche.id,
      facts: %{"word_count" => 400}
    )

    %{kept_rows: rows, summaries: [summary]} = Report.build(run, [:kept_rows])

    assert Enum.find(rows, &(&1.id == ranked.id)).figures =~ "your site's position 12.0"
    assert Enum.find(rows, &(&1.id == unranked.id)).figures =~ "your site doesn't show up"
    assert summary.site_page == "https://strona-testowa.example/kawa"
  end

  test "an Existing Site run's summary for a Niche without a page of the site names none" do
    run = ready_run(%{mode: :existing_site, domain: "strona-testowa.example"})
    niche_with_phrase(run, %{volume: 300, labels: nil})
    insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})

    %{summaries: [summary]} = Report.build(run, [])

    assert summary.site_page == nil
  end

  test "a Niche's page gives its detail, its price check, and how many competitor pages a check would read, with no comparison for a New Idea" do
    run = ready_run()
    niche = niche_with_phrase(run, %{volume: 300, labels: labels(%{"direct_competitor" => 2, "blog" => 8})})
    %{start_here: summary} = Report.build(run, [])

    page = Report.detail(run, summary)

    assert %{phrases: [%{checked?: true}], checked_share: 100} = page.detail
    assert page.price_check == nil
    assert page.competitor_page_count == 2
    assert page.page_comparison == nil
    assert summary.niche.id == niche.id
  end

  test "an Existing Site Niche's page with a price check compares the site's page with the competitors'" do
    run = ready_run(%{mode: :existing_site, domain: "strona-testowa.example"})
    niche = niche_with_phrase(run, %{volume: 300, labels: nil})
    insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    price_check = insert(:price_check, run: run, niche: niche, status: :done)
    insert(:competitor_page, price_check: price_check, outcome: :no_prices)
    %{start_here: summary} = Report.build(run, [])

    page = Report.detail(run, summary)

    assert page.price_check.id == price_check.id
    assert %{site: %{}, competitors: [_competitor]} = page.page_comparison
  end

  defp ready_run(attrs \\ %{}) do
    insert(:run, Map.merge(%{status: :awaiting_choice, steps: build_run_steps(Map.new(1..7, &{&1, :done}))}, attrs))
  end

  defp niche_with_phrase(%Run{} = run, %{volume: volume, labels: labels}) do
    niche = insert(:niche, run: run)
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza raportu"))
    insert(:metrics, phrase: phrase, location_code: Run.market_location_code(run), search_volume: volume, cpc: nil)
    insert(:run_phrase, run: run, phrase: phrase, niche: niche)
    if labels, do: insert(:serp_assessment, run: run, phrase: phrase, labels: labels)
    niche
  end

  defp labels(counts_by_page_type) do
    counts_by_page_type
    |> Enum.flat_map(fn {page_type, count} -> List.duplicate(page_type, count) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {page_type, position} -> %{"position" => position, "page_type" => page_type} end)
  end
end
