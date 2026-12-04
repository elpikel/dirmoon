defmodule Dirmoon.Workers.CheckCompetitionTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import ExUnit.CaptureLog
  import Mox

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Competition.SerpSnapshot
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Workers.CheckCompetition
  alias Dirmoon.Workers.RecommendNiches

  test "the top 10 is fetched for the kept phrases with the highest country volume, up to the configured limit" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    limit = Application.fetch_env!(:dirmoon, :serp_phrase_limit)
    checked = Enum.map(1..limit, &phrase_in_niche(run, niche, "fraza sprawdzana", 1000 - &1))
    without_volume = phrase_in_niche_without_volume(run, niche, "fraza bez wolumenu")
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, limit, fn request ->
      send(test_process, {:serp_request, request})
      serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    requested = received_serp_requests()

    assert Enum.map(requested, & &1.phrase) == Enum.map(checked, & &1.phrase.phrase)
    assert Enum.all?(requested, &(&1.location_code == run.location_code and &1.language_code == run.language_code))
    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: without_volume.keyword_id)
  end

  test "a run with a city asks for the top 10 seen in that city, stores it for the city and reuses the city's snapshot" do
    run = insert(:run, city: "Płock", city_location_code: 9_990_555, steps: build_run_steps())
    niche = insert(:niche, run: run)
    bought = phrase_in_niche(run, niche, "fraza miejska kupiona", 500)
    reused = phrase_in_niche(run, niche, "fraza miejska gotowa", 400)
    insert(:serp_snapshot, phrase: bought.phrase, location_code: run.location_code)
    city_snapshot = insert(:serp_snapshot, phrase: reused.phrase, location_code: 9_990_555)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn request ->
      send(test_process, {:serp_request, request})
      serp_answer(serp_rows(["blog.example.pl"]))
    end)

    stub(Dirmoon.LLMMock, :structured, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert [%{phrase: phrase, location_code: 9_990_555}] = received_serp_requests()
    assert phrase == bought.phrase.phrase
    assert Repo.get_by!(SerpSnapshot, keyword_id: bought.keyword_id, location_code: 9_990_555)

    assert %SerpAssessment{serp_snapshot_id: snapshot_id, reused_snapshot: true} =
             Repo.get_by!(SerpAssessment, run_id: run.id, keyword_id: reused.keyword_id)

    assert snapshot_id == city_snapshot.id
  end

  test "decimals in the top 10's raw answer are stored as decimal strings in the snapshot and the ledger" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "fraza z kosztem", 500)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request ->
      {:ok,
       %{
         rows: serp_rows(["blog.example.pl"]),
         raw: %{"tasks" => [%{"cost" => Decimal.new("0.002")}]},
         cost: Decimal.new("0.002")
       }}
    end)

    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    snapshot_row = %{table: "serp_snapshots", where: "keyword_id = $1", value: run_phrase.keyword_id}

    assert [%{"tasks" => [%{"cost" => "0.002"}]}] = stored_json(Map.put(snapshot_row, :column, "raw"))

    assert [[%{"position" => 1, "domain" => "blog.example.pl", "title" => "Wynik 1"}]] =
             stored_json(Map.put(snapshot_row, :column, "results"))

    assert [[%{"position" => 1, "page_type" => "blog"}]] =
             stored_json(%{table: "serp_assessments", column: "labels", where: "run_id = $1", value: run.id})

    assert [%{"raw" => %{"tasks" => [%{"cost" => "0.002"}]}}, %{"labels" => [_label]}] =
             stored_json(%{table: "api_requests", column: "response", where: "run_id = $1", value: run.id})

    assert [%{"checked" => 1, "weak" => 1}] =
             stored_json(%{table: "run_steps", column: "output", where: "run_id = $1 AND number = 5", value: run.id})
  end

  test "rejected phrases and phrases outside a niche are not checked" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, "hotel dla psów", 100)
    rejected = phrase_in_niche(run, niche, "hotel w zakopanem", 900)

    RunPhrase
    |> from(as: :run_phrase)
    |> where([run_phrase: run_phrase], run_phrase.id == ^rejected.id)
    |> Repo.update_all(set: [status: :rejected])

    ungrouped = insert(:run_phrase, run: run, phrase: insert(:phrase, phrase: unique_phrase_text("psi hotel")))
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn request ->
      send(test_process, {:serp_request, request.phrase})
      serp_answer([])
    end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert_received {:serp_request, phrase}
    assert phrase == checked.phrase.phrase
    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: rejected.keyword_id)
    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: ungrouped.keyword_id)
  end

  test "a snapshot fetched less than 30 days ago is reused without a SERP request" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    snapshot =
      insert(:serp_snapshot,
        phrase: run_phrase.phrase,
        location_code: run.location_code,
        fetched_at: DateTime.shift(DateTime.utc_now(:second), day: -29)
      )

    expect(Dirmoon.DataForSEOMock, :serp_top10, 0, fn _request -> serp_answer([]) end)
    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{serp_snapshot_id: snapshot_id, reused_snapshot: true} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert snapshot_id == snapshot.id
    assert %RunStep{output: %{"reused_snapshots" => 1}} = step(run, 5)
    refute Repo.get_by(ApiRequest, run_id: run.id, operation: "serp_top10")
  end

  test "a snapshot older than 30 days is fetched again and stored as a new snapshot" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    old_snapshot =
      insert(:serp_snapshot,
        phrase: run_phrase.phrase,
        location_code: run.location_code,
        fetched_at: DateTime.shift(DateTime.utc_now(:second), day: -31)
      )

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer(serp_rows(["nowy-wynik.example"])) end)
    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{serp_snapshot_id: snapshot_id, reused_snapshot: false} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    refute snapshot_id == old_snapshot.id
    assert %SerpSnapshot{results: [%{"domain" => "nowy-wynik.example"}]} = Repo.get!(SerpSnapshot, snapshot_id)
  end

  test "another account's fresh snapshot is reused but the run asks for its own labels" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)
    snapshot = insert(:serp_snapshot, phrase: run_phrase.phrase, location_code: run.location_code)
    other_run = insert(:run)

    other_assessment =
      insert(:serp_assessment, run: other_run, phrase: run_phrase.phrase, serp_snapshot: snapshot, verdict: :weak)

    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "direct_competitor"))

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{serp_snapshot_id: snapshot_id, verdict: :strong} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert snapshot_id == snapshot.id
    assert Repo.reload!(other_assessment).labels == other_assessment.labels
  end

  test "each result gets one page type, stored for the run and not in the shared snapshot" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)
    rows = serp_rows(["psi-hotel.example", "katalog.example", "forum.example"])

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer(rows) end)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{task: :label_serp} ->
      label_answer([
        %{"position" => 3, "page_type" => "forum"},
        %{"position" => 1, "page_type" => "direct_competitor"},
        %{"position" => 2, "page_type" => "directory"}
      ])
    end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{labels: labels, serp_snapshot_id: snapshot_id} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert labels == [
             %{"position" => 1, "page_type" => "direct_competitor"},
             %{"position" => 2, "page_type" => "directory"},
             %{"position" => 3, "page_type" => "forum"}
           ]

    assert %SerpSnapshot{results: results, keyword_id: keyword_id, location_code: location_code} =
             Repo.get!(SerpSnapshot, snapshot_id)

    assert keyword_id == run_phrase.keyword_id
    assert location_code == run.location_code

    assert results == [
             %{
               "position" => 1,
               "url" => "https://psi-hotel.example/",
               "domain" => "psi-hotel.example",
               "title" => "Wynik 1"
             },
             %{"position" => 2, "url" => "https://katalog.example/", "domain" => "katalog.example", "title" => "Wynik 2"},
             %{"position" => 3, "url" => "https://forum.example/", "domain" => "forum.example", "title" => "Wynik 3"}
           ]
  end

  test "a result from a big site is stored as a big portal whatever the model called it, and the prompt says what one is" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "fraza z dużym serwisem", 500)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request ->
      serp_answer(serp_rows(["www.yelp.com", "katalog-testowy.example.pl", "reddit.com"]))
    end)

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:prompt, request.prompt})
      label_all(request, "directory")
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{labels: labels, verdict: :medium} =
             Repo.get_by!(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert Enum.map(labels, & &1["page_type"]) == ["portal", "directory", "portal"]
    assert_received {:prompt, prompt}
    assert prompt =~ "a national directory or review site such as Yelp or Tripadvisor"
  end

  test "labels for positions outside the top 10, unknown page types and repeated positions are ignored" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request ->
      serp_answer(serp_rows(["blog.example", "forum.example"]))
    end)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      label_answer([
        %{"position" => 1, "page_type" => "blog"},
        %{"position" => 1, "page_type" => "portal"},
        %{"position" => 2, "page_type" => "sklep"},
        %{"position" => 2, "page_type" => "forum"},
        %{"position" => 11, "page_type" => "portal"}
      ])
    end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{labels: labels} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert labels == [%{"position" => 1, "page_type" => "blog"}, %{"position" => 2, "page_type" => "forum"}]
  end

  @tag :capture_log
  test "an answer that doesn't label every result is not stored and the step is retried" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request ->
      serp_answer(serp_rows(["blog.example", "forum.example"]))
    end)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      label_answer([%{"position" => 1, "page_type" => "blog"}])
    end)

    assert {:error, "The model did not label every result"} = perform_job(CheckCompetition, %{run_id: run.id})

    refute Repo.get_by(ApiRequest, run_id: run.id, operation: "label_serp")
    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)
  end

  test "an empty top 10 is assessed as weak without asking the model" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer([]) end)
    expect(Dirmoon.LLMMock, :structured, 0, fn _request -> label_answer([]) end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{labels: [], verdict: :weak} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)
  end

  test "each phrase's verdict is stored and the step is done with the counts" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    weak = phrase_in_niche(run, niche, "hotel dla psów", 300)
    strong = phrase_in_niche(run, niche, "hotel dla psa cena", 200)
    medium = phrase_in_niche(run, niche, "psi hotel opinie", 100)
    page_types = %{weak.phrase.phrase => "forum", strong.phrase.phrase => "direct_competitor"}

    stub(Dirmoon.DataForSEOMock, :serp_top10, fn _request ->
      serp_answer(serp_rows(Enum.map(1..10, &"wynik-#{&1}.example")))
    end)

    stub(Dirmoon.LLMMock, :structured, fn %{input: %{phrase: phrase}} = request ->
      label_all(request, Map.get(page_types, phrase, "portal"))
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert verdict(run, weak) == :weak
    assert verdict(run, strong) == :strong
    assert verdict(run, medium) == :medium

    assert %RunStep{status: :done, result: "3 of 3 searches checked", output: output} = step(run, 5)

    assert output == %{
             "checked" => 3,
             "total" => 3,
             "reused_snapshots" => 0,
             "weak" => 1,
             "medium" => 1,
             "strong" => 1,
             "rejected" => 0,
             "rejected_phrases" => []
           }
  end

  test "subscribers are told after each phrase how many are checked and who holds its top 10" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, "hotel dla psów", 300)
    second = phrase_in_niche(run, niche, "hotel dla psa cena", 200)
    Research.subscribe(run)

    stub(Dirmoon.DataForSEOMock, :serp_top10, fn _request ->
      serp_answer(serp_rows(Enum.map(1..10, &"wynik-#{&1}.example")))
    end)

    stub(Dirmoon.LLMMock, :structured, fn %{input: %{results: results}} ->
      results
      |> Enum.map(&%{"position" => &1.position, "page_type" => page_type_at(&1.position)})
      |> label_answer()
    end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    run_id = run.id
    first_text = first.phrase.phrase
    first_keyword_id = first.keyword_id
    second_text = second.phrase.phrase
    second_keyword_id = second.keyword_id

    assert_received {:run_progress, ^run_id,
                     %{
                       step: 5,
                       checked: 1,
                       total: 2,
                       phrase: ^first_text,
                       keyword_id: ^first_keyword_id,
                       holders: "guides and blogs, forums",
                       verdict: :weak
                     }}

    assert_received {:run_progress, ^run_id,
                     %{
                       step: 5,
                       checked: 2,
                       total: 2,
                       phrase: ^second_text,
                       keyword_id: ^second_keyword_id,
                       holders: "guides and blogs, forums",
                       verdict: :weak
                     }}
  end

  test "the prompt carries the business, the mode with the site's domain and the ten results" do
    run =
      insert(:run,
        description: "Hotel dla psów pod miastem",
        mode: :existing_site,
        domain: "psi-hotel.example",
        steps: build_run_steps()
      )

    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer(serp_rows(["katalog.example"])) end)

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      label_all(request, "directory")
    end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert_received {:llm_request, %{task: :label_serp, prompt: prompt, input: input}}
    assert prompt =~ "Hotel dla psów pod miastem"
    assert prompt =~ "psi-hotel.example"
    assert prompt =~ "1. katalog.example: Wynik 1 (https://katalog.example/)"
    assert prompt =~ "(in Polish)"

    assert input == %{
             phrase: run_phrase.phrase.phrase,
             results: [%{position: 1, url: "https://katalog.example/", domain: "katalog.example", title: "Wynik 1"}]
           }
  end

  @tag :capture_log
  test "a retry after an error on the third phrase doesn't check the first two again" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, "hotel dla psów", 300)
    phrase_in_niche(run, niche, "hotel dla psa cena", 200)
    third = phrase_in_niche(run, niche, "psi hotel opinie", 100)
    third_text = third.phrase.phrase
    rows = serp_rows(["blog.example"])

    expect(Dirmoon.DataForSEOMock, :serp_top10, 3, fn
      %{phrase: ^third_text} -> {:error, "DataForSEO: Internal Error"}
      _request -> serp_answer(rows)
    end)

    expect(Dirmoon.LLMMock, :structured, 2, &label_all(&1, "blog"))

    assert {:error, "DataForSEO: Internal Error"} = perform_job(CheckCompetition, %{run_id: run.id})

    assert SerpAssessment
           |> from(as: :serp_assessment)
           |> where([serp_assessment: serp_assessment], serp_assessment.run_id == ^run.id)
           |> Repo.aggregate(:count) == 2

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn %{phrase: ^third_text} -> serp_answer(rows) end)
    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id}, attempt: 2)
    assert %RunStep{status: :done, result: "3 of 3 searches checked"} = step(run, 5)
  end

  @tag :capture_log
  test "a retry after the model failed labels the top 10 the run bought, not counting it as reused" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer(serp_rows(["blog.example"])) end)
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> {:error, "LLM: timeout"} end)

    assert {:error, "LLM: timeout"} = perform_job(CheckCompetition, %{run_id: run.id})

    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id}, attempt: 2)

    assert [%SerpSnapshot{id: snapshot_id}] =
             SerpSnapshot
             |> from(as: :serp_snapshot)
             |> where([serp_snapshot: serp_snapshot], serp_snapshot.keyword_id == ^run_phrase.keyword_id)
             |> Repo.all()

    assert %SerpAssessment{serp_snapshot_id: ^snapshot_id, reused_snapshot: false} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)

    assert %RunStep{output: %{"reused_snapshots" => 0}} = step(run, 5)
  end

  @tag :capture_log
  test "a job a restart left executing that Lifeline put back runs the Step again without buying what the run stored" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    assessed = phrase_in_niche(run, niche, "hotel dla psów", 300)
    bought = phrase_in_niche(run, niche, "hotel dla psa cena", 200)
    bought_text = bought.phrase.phrase

    expect(Dirmoon.DataForSEOMock, :serp_top10, 2, fn _request -> serp_answer(serp_rows(["blog.example"])) end)

    expect(Dirmoon.LLMMock, :structured, 2, fn
      %{input: %{phrase: ^bought_text}} -> {:error, "LLM: timeout"}
      request -> label_all(request, "blog")
    end)

    assert {:error, "LLM: timeout"} = perform_job(CheckCompetition, %{run_id: run.id})

    %{run_id: run.id}
    |> CheckCompetition.new()
    |> Oban.insert!()
    |> Ecto.Changeset.change(state: "available", attempt: 1)
    |> Repo.update!()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 0, fn _request -> serp_answer([]) end)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrase: ^bought_text}} = request ->
      label_all(request, "blog")
    end)

    assert %{success: 1} = Oban.drain_queue(queue: :pipeline)

    assert %RunStep{status: :done, result: "2 of 2 searches checked"} = step(run, 5)
    assert verdict(run, assessed) == :weak
  end

  test "a Step 5 job is stopped after 30 minutes; the Phrases it checked stay checked for the next attempt" do
    assert CheckCompetition.timeout(%Oban.Job{}) == to_timeout(minute: 30)
  end

  @tag :capture_log
  test "a top 10 the run bought is replayed from its ledger after it expired without storing a second snapshot" do
    run = insert(:run, steps: build_run_steps())
    run_phrase = phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer(serp_rows(["blog.example"])) end)
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> {:error, "LLM: timeout"} end)

    assert {:error, "LLM: timeout"} = perform_job(CheckCompetition, %{run_id: run.id})

    age_bought_top10(run, 31)
    expect(Dirmoon.LLMMock, :structured, 1, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id}, attempt: 2)

    assert [%SerpSnapshot{id: snapshot_id}] =
             SerpSnapshot
             |> from(as: :serp_snapshot)
             |> where([serp_snapshot: serp_snapshot], serp_snapshot.keyword_id == ^run_phrase.keyword_id)
             |> Repo.all()

    assert %SerpAssessment{serp_snapshot_id: ^snapshot_id, reused_snapshot: false} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id)
  end

  test "a run stopped while the step works is not checked any further" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, "hotel dla psów", 300)
    second = phrase_in_niche(run, niche, "hotel dla psa cena", 200)

    stub(Dirmoon.DataForSEOMock, :serp_top10, fn _request ->
      Run
      |> from(as: :run)
      |> where([run: stored_run], stored_run.id == ^run.id)
      |> Repo.update_all(set: [status: :stopped])

      serp_answer(serp_rows(["blog.example"]))
    end)

    stub(Dirmoon.LLMMock, :structured, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{labels: [%{"page_type" => "blog"}], verdict: :weak} =
             Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: first.keyword_id)

    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: second.keyword_id)
    assert %RunStep{status: :waiting, error: nil} = step(run, 5)
    assert Repo.reload!(run).status == :stopped
  end

  test "a run without phrases in niches skips the step" do
    run = insert(:run, steps: build_run_steps())

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %RunStep{status: :skipped, result: "No searches to check"} = step(run, 5)
  end

  test "for a new idea the current positions step is skipped and the recommendations step is enqueued" do
    run = insert(:run, mode: :new_idea, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done}))
    phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)
    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer([]) end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %RunStep{status: :skipped} = step(run, 6)
    assert_enqueued(worker: RecommendNiches, args: %{run_id: run.id})
  end

  test "for an existing site the current positions step is enqueued" do
    run =
      insert(:run,
        mode: :existing_site,
        domain: "psi-hotel.example",
        steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done})
      )

    phrase_in_niche(run, insert(:niche, run: run), "hotel dla psów", 100)
    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> serp_answer([]) end)

    :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert_enqueued(worker: Dirmoon.Workers.FetchCurrentPositions, args: %{run_id: run.id})
  end

  test "a whole-world run reads Google's first page from its stored first-page country and stores it for that country" do
    run = insert(:whole_world_run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, "kayak rental", 900)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn request ->
      send(test_process, {:serp_request, request})
      serp_answer(serp_rows(["blog.example.com"]))
    end)

    stub(Dirmoon.LLMMock, :structured, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert [request] = received_serp_requests()

    assert request == %{
             phrase: checked.phrase.phrase,
             location_code: run.first_page_location_code,
             language_code: run.language_code
           }

    assert Repo.get_by!(SerpSnapshot, keyword_id: checked.keyword_id, location_code: run.first_page_location_code)
  end

  test "a whole-world run reuses a fresh first page of its first-page country, as any run there would" do
    run = insert(:whole_world_run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, "kayak rental", 900)
    snapshot = insert(:serp_snapshot, phrase: checked.phrase, location_code: run.first_page_location_code)

    stub(Dirmoon.LLMMock, :structured, &label_all(&1, "blog"))

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %SerpAssessment{serp_snapshot_id: snapshot_id, reused_snapshot: true} =
             Repo.get_by!(SerpAssessment, run_id: run.id, keyword_id: checked.keyword_id)

    assert snapshot_id == snapshot.id
  end

  test "a search whose first page can't be read is asked once, then left out of the research with the reason" do
    run = insert(:run, city: "Gdańsk", city_location_code: 9_990_602, steps: build_run_steps())
    niche = insert(:niche, run: run)
    left_out = phrase_in_niche(run, niche, "fraza nie do sprawdzenia", 500)
    checked = phrase_in_niche(run, niche, "fraza sprawdzona", 400)
    left_out_text = left_out.phrase.phrase
    test_process = self()
    Research.subscribe(run)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 2, fn
      %{phrase: ^left_out_text} = request ->
        send(test_process, {:serp_request, request})
        service_error()

      _request ->
        serp_answer(serp_rows(["blog.example.pl"]))
    end)

    stub(Dirmoon.LLMMock, :structured, &label_all(&1, "blog"))

    log = capture_log(fn -> assert :ok = perform_job(CheckCompetition, %{run_id: run.id}) end)

    assert log =~
             "Step 5 couldn't read Google's first page for run #{run.id}, phrase #{left_out.keyword_id}, " <>
               "location 9990602: status 40101, DataForSEO: Internal SE Server Error.; the search is left out"

    refute log =~ run.description

    assert Enum.map(received_serp_requests(), & &1.location_code) == [9_990_602]

    assert %RunPhrase{status: :rejected, cluster_id: nil, rejection_reason: reason} = Repo.reload!(left_out)
    assert reason == "I couldn't read the first 10 results Google shows for this search"
    assert %RunPhrase{status: :kept} = Repo.reload!(checked)
    refute Repo.get_by(SerpAssessment, run_id: run.id, keyword_id: left_out.keyword_id)
    refute Repo.get_by(SerpSnapshot, keyword_id: left_out.keyword_id)
    assert serp_top10_location_codes(run, left_out_text) == []
    assert verdict(run, checked) == :weak

    assert %RunStep{
             status: :done,
             result: "1 of 1 search checked, 1 search left out: I couldn't read the first 10 results Google shows for it",
             output: output
           } = step(run, 5)

    assert %{"checked" => 1, "total" => 1, "rejected" => 1, "rejected_phrases" => [rejected]} = output

    assert rejected == %{
             "phrase_id" => left_out.keyword_id,
             "location_code" => 9_990_602,
             "status_code" => 40_101,
             "message" => "DataForSEO: Internal SE Server Error."
           }

    run_id = run.id
    checked_id = checked.keyword_id
    assert_received {:run_progress, ^run_id, %{step: 5, checked: 1, total: 2, keyword_id: ^checked_id}}
  end

  @tag :capture_log
  test "a country run's searches left out are counted in the plural, each asked once at the country" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    first_left_out = phrase_in_niche(run, niche, "pierwsza fraza nie do sprawdzenia", 500)
    second_left_out = phrase_in_niche(run, niche, "druga fraza nie do sprawdzenia", 400)
    phrase_in_niche(run, niche, "fraza sprawdzona", 300)
    left_out_texts = [first_left_out.phrase.phrase, second_left_out.phrase.phrase]
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 3, fn %{phrase: phrase} = request ->
      send(test_process, {:serp_request, request})
      if phrase in left_out_texts, do: service_error(), else: serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert Enum.all?(received_serp_requests(), &(&1.location_code == run.location_code))

    assert %RunStep{
             result:
               "1 of 1 search checked, 2 searches left out: I couldn't read the first 10 results Google shows for them",
             output: output
           } = step(run, 5)

    assert Enum.map(output["rejected_phrases"], & &1["phrase_id"]) ==
             [first_left_out.keyword_id, second_left_out.keyword_id]

    assert Enum.map([first_left_out, second_left_out], &Repo.reload!(&1).status) == [:rejected, :rejected]
  end

  @tag :capture_log
  test "when no search at all can be checked the step fails with the service's message and leaves out nothing" do
    run = insert(:run, city: "Gdańsk", city_location_code: 9_990_603, steps: build_run_steps())
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, "pierwsza fraza", 500)
    second = phrase_in_niche(run, niche, "druga fraza", 400)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 2, fn _request -> service_error() end)

    assert {:cancel, "DataForSEO: Internal SE Server Error."} =
             perform_job(CheckCompetition, %{run_id: run.id}, attempt: 3)

    assert %RunStep{status: :failed, error: "DataForSEO: Internal SE Server Error."} = step(run, 5)
    assert Repo.reload!(run).status == :failed

    niche_id = niche.id

    assert [%RunPhrase{status: :kept, cluster_id: ^niche_id}, %RunPhrase{status: :kept, cluster_id: ^niche_id}] =
             Enum.map([first, second], &Repo.reload!/1)
  end

  @tag :capture_log
  test "a search checked by an earlier attempt counts as checked, so the step finishes and leaves out the rest" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    assessed = phrase_in_niche(run, niche, "fraza sprawdzona wcześniej", 500)
    left_out = phrase_in_niche(run, niche, "fraza nie do sprawdzenia", 400)
    insert(:serp_assessment, run: run, phrase: assessed.phrase, verdict: :weak)

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> service_error() end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result: "1 of 1 search checked, 1 search left out: I couldn't read the first 10 results Google shows for it",
             output: output
           } = step(run, 5)

    assert [%{"phrase_id" => phrase_id}] = output["rejected_phrases"]
    assert phrase_id == left_out.keyword_id
    assert Repo.reload!(left_out).status == :rejected
  end

  @tag :capture_log
  test "a refusal of the account fails the step at once, without asking for any other search" do
    run = insert(:run, city: "Gdańsk", city_location_code: 9_990_604, steps: build_run_steps())
    niche = insert(:niche, run: run)
    refused = phrase_in_niche(run, niche, "fraza odmówiona", 500)
    phrase_in_niche(run, niche, "fraza niesprawdzana", 400)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn request ->
      send(test_process, {:serp_request, request})
      {:error, "DataForSEO: Insufficient Funds."}
    end)

    assert {:cancel, "DataForSEO: Insufficient Funds."} = perform_job(CheckCompetition, %{run_id: run.id}, attempt: 3)

    assert [%{location_code: 9_990_604}] = received_serp_requests()
    assert %RunStep{status: :failed, error: "DataForSEO: Insufficient Funds."} = step(run, 5)
    assert Repo.reload!(refused).status == :kept
  end

  @tag :capture_log
  test "a search left out is never asked for again: not on resume, nor when the step runs again" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    left_out = phrase_in_niche(run, niche, "fraza nie do sprawdzenia", 500)
    checked = phrase_in_niche(run, niche, "fraza sprawdzona", 400)
    left_out_text = left_out.phrase.phrase

    expect(Dirmoon.DataForSEOMock, :serp_top10, 2, fn
      %{phrase: ^left_out_text} -> service_error()
      _request -> serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    expect(Dirmoon.DataForSEOMock, :serp_top10, 0, fn _request -> serp_answer([]) end)
    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    run |> step(5) |> RunStep.reset_changeset() |> Repo.update!()
    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert verdict(run, checked) == :weak
    assert %RunStep{status: :done, result: "1 of 1 search checked", output: %{"rejected" => 0}} = step(run, 5)
  end

  @tag :capture_log
  test "a search left out no longer counts in its Niche, and a Niche left with none is no longer listed nor counted" do
    run = insert(:run, mode: :new_idea, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done}))
    emptied_niche = insert(:niche, run: run)
    kept_niche = insert(:niche, run: run)
    left_out = phrase_in_niche(run, emptied_niche, "fraza nie do sprawdzenia", 9000)
    second_left_out = phrase_in_niche(run, kept_niche, "druga fraza nie do sprawdzenia", 8000)
    checked = phrase_in_niche(run, kept_niche, "fraza sprawdzona", 4000)
    left_out_texts = [left_out.phrase.phrase, second_left_out.phrase.phrase]

    stub(Dirmoon.DataForSEOMock, :serp_top10, fn %{phrase: phrase} ->
      if phrase in left_out_texts, do: service_error(), else: serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})
    assert :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert [%{niche: %{id: kept_niche_id}, demand: 4000, recommendation: :go}] = summaries = Niches.list_summaries(run)
    assert kept_niche_id == kept_niche.id
    assert Repo.get(Niche, emptied_niche.id)

    assert %{phrases: 1, niches: 1, top_phrase: %{phrase: top_phrase}} = Niches.answer(run, summaries)
    assert top_phrase == checked.phrase.phrase

    assert %RunStep{status: :done, output: %{"niches" => 1, "go" => 1, "harder" => 0, "skip" => 0}} = step(run, 7)
  end

  test "while it checks, the step stores how many of the picked searches it has been through, those assessed before counting at once" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    assessed_before = phrase_in_niche(run, niche, "fraza sprawdzona", 900)
    to_check = phrase_in_niche(run, niche, "fraza do sprawdzenia", 800)
    snapshot = insert(:serp_snapshot, phrase: assessed_before.phrase, location_code: run.location_code)
    insert(:serp_assessment, run: run, phrase: assessed_before.phrase, serp_snapshot: snapshot)
    test_process = self()

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn %{phrase: phrase} ->
      assert phrase == to_check.phrase.phrase
      send(test_process, {:progress, step(run, 5).progress})
      serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert_received {:progress, %{"done" => 1, "total" => 2}}
  end

  @tag :capture_log
  test "a search whose first page couldn't be read counts as gone through" do
    run = insert(:run, steps: build_run_steps())
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, "fraza nieczytelna", 900)
    phrase_in_niche(run, niche, "fraza czytelna", 800)
    test_process = self()

    Dirmoon.DataForSEOMock
    |> expect(:serp_top10, 1, fn _request ->
      running_step = step(run, 5)

      running_step
      |> Ecto.Changeset.change(updated_at: DateTime.shift(running_step.updated_at, second: -5))
      |> Repo.update!()

      service_error()
    end)
    |> expect(:serp_top10, 1, fn _request ->
      send(test_process, {:progress, step(run, 5).progress})
      serp_answer([])
    end)

    assert :ok = perform_job(CheckCompetition, %{run_id: run.id})

    assert_received {:progress, %{"done" => 1, "total" => 2}}
  end

  @tag :capture_log
  test "the keyword service refusing dirmoon's account fails the step and the run at the first attempt" do
    run = insert(:run, steps: build_run_steps())
    phrase_in_niche(run, insert(:niche, run: run), "fraza bez kredytu", 500)
    refusal = %{service: "DataForSEO", status_code: 40_200, message: "Payment Required."}

    expect(Dirmoon.DataForSEOMock, :serp_top10, 1, fn _request -> {:error, {:account_refused, refusal}} end)

    assert {:cancel, {:account_refused, ^refusal}} = perform_job(CheckCompetition, %{run_id: run.id})

    assert %RunStep{status: :failed, error: "Account refused by DataForSEO: Payment Required. (40200)"} = step(run, 5)
    assert %Run{status: :failed} = Repo.reload!(run)
  end

  defp phrase_in_niche(run, niche, text, search_volume) do
    phrase = insert(:phrase, phrase: unique_phrase_text(text))
    insert(:metrics, phrase: phrase, location_code: Run.market_location_code(run), search_volume: search_volume)
    insert(:run_phrase, run: run, phrase: phrase, niche: niche)
  end

  defp phrase_in_niche_without_volume(run, niche, text) do
    insert(:run_phrase, run: run, phrase: insert(:phrase, phrase: unique_phrase_text(text)), niche: niche)
  end

  defp received_serp_requests do
    receive do
      {:serp_request, request} -> [request | received_serp_requests()]
    after
      0 -> []
    end
  end

  defp serp_rows(domains) do
    domains
    |> Enum.with_index(1)
    |> Enum.map(fn {domain, position} ->
      %{position: position, url: "https://#{domain}/", domain: domain, title: "Wynik #{position}"}
    end)
  end

  defp serp_answer(rows), do: {:ok, %{rows: rows, raw: %{"tasks" => []}, cost: Decimal.new("0.002")}}

  defp service_error,
    do: {:error, {:service_error, %{status_code: 40_101, message: "DataForSEO: Internal SE Server Error."}}}

  defp serp_top10_location_codes(run, phrase_text) do
    ApiRequest
    |> from(as: :api_request)
    |> where([api_request: api_request], api_request.run_id == ^run.id and api_request.operation == "serp_top10")
    |> Repo.all()
    |> Enum.filter(&(&1.request["phrase"] == phrase_text))
    |> Enum.map(& &1.request["location_code"])
  end

  defp label_all(%{input: %{results: results}}, page_type) do
    results
    |> Enum.map(&%{"position" => &1.position, "page_type" => page_type})
    |> label_answer()
  end

  defp label_answer(labels), do: {:ok, %{"labels" => labels}, Decimal.new("0.001")}

  defp page_type_at(position) when position <= 4, do: "blog"
  defp page_type_at(position) when position <= 7, do: "forum"
  defp page_type_at(_position), do: "portal"

  defp age_bought_top10(run, days) do
    aged_at = DateTime.shift(DateTime.utc_now(:second), day: -days)

    ApiRequest
    |> from(as: :api_request)
    |> where([api_request: api_request], api_request.run_id == ^run.id and api_request.operation == "serp_top10")
    |> Repo.all()
    |> Enum.each(fn api_request ->
      api_request
      |> Ecto.Changeset.change(response: Map.put(api_request.response, "fetched_at", DateTime.to_iso8601(aged_at)))
      |> Repo.update!()
    end)

    SerpSnapshot
    |> from(as: :serp_snapshot)
    |> join(:inner, [serp_snapshot: serp_snapshot], run_phrase in RunPhrase,
      as: :run_phrase,
      on: run_phrase.keyword_id == serp_snapshot.keyword_id and run_phrase.run_id == ^run.id
    )
    |> Repo.update_all(set: [fetched_at: aged_at])
  end

  defp verdict(run, run_phrase) do
    Repo.get_by!(SerpAssessment, run_id: run.id, keyword_id: run_phrase.keyword_id).verdict
  end

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)
end
