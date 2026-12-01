defmodule Dirmoon.Workers.FetchCurrentPositionsTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Mox

  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research
  alias Dirmoon.Research.Pipeline
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Workers.FetchCurrentPositions
  alias Dirmoon.Workers.MatchSitePages
  alias Dirmoon.Workers.RecommendNiches

  @domain "kancelaria-testowa.pl"

  test "when the step is done the matching of the site's pages to the Niches is enqueued, and the step goes on as before" do
    run = existing_site_run()
    stub_ranked(fn _request -> ranked([]) end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :done} = step(run, 6)
    assert_enqueued(worker: MatchSitePages, args: %{run_id: run.id})
    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})
  end

  @tag :capture_log
  test "a step that fails its attempt enqueues no matching" do
    run = existing_site_run()
    stub_ranked(fn _request -> {:error, "DataForSEO: HTTP 500"} end)

    assert {:error, "DataForSEO: HTTP 500"} = perform_job(FetchCurrentPositions, %{run_id: run.id}, attempt: 1)

    refute_enqueued(worker: MatchSitePages)
  end

  test "positions are matched to phrases regardless of case and extra whitespace" do
    run = existing_site_run()
    phrase = run_phrase(run, "rozwód bez orzekania")
    shouted_phrase = "  " <> (phrase.phrase.phrase |> String.upcase() |> String.replace(" ", "   ")) <> " "

    stub_ranked(fn _request -> ranked([ranked_row(shouted_phrase, 9)]) end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert Decimal.equal?(current_position(phrase), Decimal.new("9.0"))
  end

  test "rejected phrases of the run get their current position too" do
    run = existing_site_run()
    rejected = run_phrase(run, "adwokat za darmo", %{status: :rejected, rejection_reason: "Darmowe"})

    stub_ranked(fn _request -> ranked([ranked_row(rejected.phrase.phrase, 11)]) end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert Decimal.equal?(current_position(rejected), Decimal.new("11.0"))
  end

  test "an existing site gets its positions from the ranked phrases and the step is done" do
    run = existing_site_run()
    phrase = run_phrase(run, "adwokat spadki")
    url = "https://#{@domain}/spadki"

    expect(Dirmoon.DataForSEOMock, :ranked_phrases, 1, fn %{domain: @domain} ->
      ranked([%{phrase: phrase.phrase.phrase, position: 16, url: url, search_volume: 30}])
    end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result: "1 search where your site shows up on Google, 1 at positions 8–20 (from Google's results)",
             output: %{"sources" => ["ranked_phrases", "first_pages"]}
           } = step(run, 6)

    assert %RunPhrase{current_position_url: ^url} = Repo.get!(RunPhrase, phrase.id)
    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})
  end

  test "a first page of the run with the site on it gives that search its position and address" do
    run = existing_site_run()
    phrase = run_phrase(run, "adwokat rozwód")
    url = "https://www.#{@domain}/rozwody"
    first_page(run, phrase, [%{"position" => 7, "url" => url, "domain" => "www." <> @domain, "title" => "Rozwody"}])
    stub_ranked(fn _request -> ranked([]) end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result: "1 search where your site shows up on Google, 0 at positions 8–20 (from Google's results)"
           } =
             step(run, 6)

    assert %RunPhrase{current_position_url: ^url} = Repo.get!(RunPhrase, phrase.id)
    assert Decimal.equal?(current_position(phrase), Decimal.new("7.0"))
  end

  test "a run whose domain was stored in its Unicode form asks for and finds the site in its ASCII form" do
    run = existing_site_run("żółw.pl")
    ranked_phrase = run_phrase(run, "hotel dla psów")
    first_page_phrase = run_phrase(run, "hotel dla kotów")
    ranked_url = "https://xn--w-uga1v8h.pl/psy"
    first_page_url = "https://www.xn--w-uga1v8h.pl/koty"

    first_page(run, first_page_phrase, [
      %{"position" => 5, "url" => first_page_url, "domain" => "www.xn--w-uga1v8h.pl", "title" => "Koty"}
    ])

    expect(Dirmoon.DataForSEOMock, :ranked_phrases, 1, fn %{domain: "xn--w-uga1v8h.pl"} ->
      ranked([%{phrase: ranked_phrase.phrase.phrase, position: 11, url: ranked_url, search_volume: 30}])
    end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :done, output: %{"matched" => 2}} = step(run, 6)
    assert %RunPhrase{current_position_url: ^ranked_url} = Repo.get!(RunPhrase, ranked_phrase.id)
    assert %RunPhrase{current_position_url: ^first_page_url} = Repo.get!(RunPhrase, first_page_phrase.id)
  end

  test "the ranked phrases are paid once and count in the run's API Cost, even when the step runs again" do
    run = existing_site_run()
    phrase = run_phrase(run, "adwokat spadki")

    expect(Dirmoon.DataForSEOMock, :ranked_phrases, 1, fn _request ->
      ranked([%{phrase: phrase.phrase.phrase, position: 12, url: "https://#{@domain}/spadki", search_volume: 30}])
    end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})
    wait_again(run, 6)
    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :done, output: %{"matched" => 1}} = step(run, 6)
    assert Decimal.equal?(Research.run_cost(run), Decimal.new("0.01"))
    verify!()
  end

  test "finding the site's positions leaves the shared market tables unchanged" do
    run = existing_site_run()
    phrase = run_phrase(run, "adwokat alimenty")
    first_page(run, phrase, [%{"position" => 3, "url" => "https://#{@domain}/", "domain" => @domain, "title" => "Start"}])
    outside_text = unique_phrase_text("fraza spoza badania")
    shared = shared_market_rows()

    stub_ranked(fn _request ->
      ranked([%{phrase: outside_text, position: 5, url: "https://#{@domain}/inne", search_volume: 20}])
    end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert shared_market_rows() == shared
  end

  test "ranked phrases DataForSEO fails to give leave the first pages only, the step done and the request not sent again" do
    run = existing_site_run()
    phrase = run_phrase(run, "adwokat rozwód")
    first_page(run, phrase, [%{"position" => 9, "url" => "https://#{@domain}/", "domain" => @domain, "title" => "Start"}])

    expect(Dirmoon.DataForSEOMock, :ranked_phrases, 1, fn _request ->
      {:error,
       {:ranked_phrases_unavailable,
        %{message: "DataForSEO: Something never documented.", raw: %{"tasks" => []}, cost: Decimal.new("0.012")}}}
    end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result: "1 search where your site shows up on Google, 1 at positions 8–20 (from Google's first pages only)",
             output: %{
               "sources" => ["first_pages"],
               "ranked_phrases_unavailable" => "DataForSEO: Something never documented."
             }
           } = step(run, 6)

    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})

    wait_again(run, 6)
    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :done, output: %{"sources" => ["first_pages"]}} = step(run, 6)
    assert Decimal.equal?(Research.run_cost(run), Decimal.new("0.012"))
    verify!()
  end

  test "Demo Data without ranked phrases leaves the first pages only and never says the site shows up nowhere" do
    run = existing_site_run()
    run_phrase(run, "adwokat spadki")
    stub_ranked(fn _request -> {:error, :not_in_demo_data} end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result:
               "Your site isn't on Google's first page for these searches; where it ranks further down couldn't be checked",
             output: %{"sources" => ["first_pages"], "ranked_phrases_unavailable" => "Demo Data has no ranked phrases"}
           } = step(run, 6)

    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})
  end

  test "running the step again clears positions the site no longer has" do
    run = existing_site_run()
    stale = run_phrase(run, "adwokat spadki", %{current_position: Decimal.new("10.0")})
    stub_ranked(fn _request -> ranked([]) end)

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert current_position(stale) == nil
  end

  @tag :capture_log
  test "a failed ranked phrases request fails the attempt so the job retries" do
    run = existing_site_run()
    stub_ranked(fn _request -> {:error, "DataForSEO: HTTP 500"} end)

    assert {:error, "DataForSEO: HTTP 500"} = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :running} = step(run, 6)
    refute_enqueued(worker: RecommendNiches)
  end

  @tag :capture_log
  test "a DataForSEO without credentials fails the step and the run at once" do
    run = existing_site_run()
    stub_ranked(fn _request -> {:error, :data_for_seo_not_configured} end)

    assert {:cancel, :data_for_seo_not_configured} = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :failed, error: "No DataForSEO credentials"} = step(run, 6)
  end

  test "a New Idea run skips Step 6 without this worker and goes on to Step 7" do
    run = insert(:run, mode: :new_idea, steps: build_run_steps(Map.new(1..5, &{&1, :done})))

    :ok = Pipeline.advance(run)

    assert %RunStep{status: :skipped, result: "New idea, no site yet"} = step(run, 6)
    refute_enqueued(worker: FetchCurrentPositions)
    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})
  end

  test "a New Idea run that reaches this worker skips the step without looking anything up" do
    run = insert(:run, mode: :new_idea, steps: build_run_steps(Map.new(1..5, &{&1, :done})))

    assert :ok = perform_job(FetchCurrentPositions, %{run_id: run.id})

    assert %RunStep{status: :skipped, result: "New idea, no site yet"} = step(run, 6)
    refute_enqueued(worker: MatchSitePages)
  end

  test "a Step 6 job is stopped after 10 minutes, its one keyword request well within" do
    assert FetchCurrentPositions.timeout(%Oban.Job{}) == to_timeout(minute: 10)
  end

  defp existing_site_run(domain \\ @domain) do
    insert(:run, mode: :existing_site, domain: domain, steps: build_run_steps(Map.new(1..5, &{&1, :done})))
  end

  defp run_phrase(run, text, attrs \\ %{}) do
    phrase = insert(:phrase, phrase: unique_phrase_text(text), language_code: run.language_code)
    :run_phrase |> insert(Map.merge(%{run: run, phrase: phrase}, attrs)) |> Repo.preload(:phrase)
  end

  defp stub_ranked(fun), do: stub(Dirmoon.DataForSEOMock, :ranked_phrases, fun)

  defp ranked(rows), do: {:ok, %{rows: rows, raw: %{"tasks" => []}, cost: Decimal.new("0.01")}}

  defp ranked_row(phrase, position),
    do: %{phrase: phrase, position: position, url: "https://#{@domain}/oferta", search_volume: 30}

  defp current_position(run_phrase), do: Repo.get!(RunPhrase, run_phrase.id).current_position

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)

  defp wait_again(run, number) do
    run |> step(number) |> Ecto.Changeset.change(status: :waiting, result: nil, output: nil) |> Repo.update!()
  end

  defp first_page(run, run_phrase, results) do
    snapshot = insert(:serp_snapshot, phrase: run_phrase.phrase, results: results)
    insert(:serp_assessment, run: run, phrase: run_phrase.phrase, serp_snapshot: snapshot)
  end

  defp shared_market_rows do
    Map.new(["keywords", "keyword_metrics", "serp_snapshots"], fn table ->
      {table, Repo.query!("SELECT * FROM #{table} ORDER BY id").rows}
    end)
  end
end
