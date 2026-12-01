defmodule Dirmoon.Workers.RecommendNichesTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Workers.RecommendNiches

  test "step 7 counts the topics to go for, the harder ones and the ones to skip, and changes no niche" do
    run = insert(:run, steps: build_run_steps(done_through(6)))
    go = insert(:niche, run: run)
    harder = insert(:niche, run: run)
    skip = insert(:niche, run: run)
    go_phrase = phrase_in_niche(run, go, %{volume: cut_off(:skip_below), cpc: "1.00"})
    harder_phrase = phrase_in_niche(run, harder, %{volume: cut_off(:skip_below) * 3, cpc: nil})
    phrase_in_niche(run, skip, %{volume: cut_off(:skip_below) - 1, cpc: nil})
    insert(:serp_assessment, run: run, phrase: go_phrase.phrase, labels: labels("blog", 10))
    insert(:serp_assessment, run: run, phrase: harder_phrase.phrase, labels: labels("direct_competitor", 10))
    niches_before = run_niches(run)

    assert :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %RunStep{
             status: :done,
             result: "1 to go for, 1 harder, 1 to skip",
             output: output
           } =
             step(run, 7)

    assert output == %{
             "niches" => 3,
             "go" => 1,
             "harder" => 1,
             "skip" => 1,
             "place" => "country",
             "skip_below" => cut_off(:skip_below)
           }

    assert run_niches(run) == niches_before
  end

  test "a single topic is counted as one topic" do
    run = insert(:run, steps: build_run_steps(done_through(6)))
    phrase_in_niche(run, insert(:niche, run: run), %{volume: cut_off(:skip_below), cpc: nil})

    :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %RunStep{result: "0 to go for, 1 harder, 0 to skip"} = step(run, 7)
  end

  test "a run judged on its city counts with the city's skip cut-off" do
    run =
      insert(:run, city: "Płock", city_location_code: 9_990_871, steps: build_run_steps(done_through(6)))

    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) - 1, cpc: nil})
    insert(:metrics, phrase: phrase.phrase, location_code: 9_990_871, search_volume: cut_off(:city_skip_below))

    :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %RunStep{output: %{"place" => "city", "skip_below" => city_skip_below, "harder" => 1, "skip" => 0}} =
             step(run, 7)

    assert city_skip_below == cut_off(:city_skip_below)
  end

  test "rejected niches and rejected phrases are left out of the counts" do
    run = insert(:run, steps: build_run_steps(done_through(6)))
    niche = insert(:niche, run: run)
    rejected_niche = insert(:niche, run: run, status: :rejected)
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) - 1, cpc: nil})
    phrase_in_niche(run, niche, %{volume: cut_off(:skip_below) * 10, cpc: nil, status: :rejected})
    phrase_in_niche(run, rejected_niche, %{volume: cut_off(:skip_below) * 10, cpc: nil})

    :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %RunStep{
             result: "0 to go for, 0 harder, 1 to skip",
             output: %{"niches" => 1, "go" => 0, "harder" => 0, "skip" => 1}
           } = step(run, 7)
  end

  test "running step 7 again gives the same result" do
    run = insert(:run, steps: build_run_steps(done_through(6)))

    Enum.each([1, 4, 9], fn multiple ->
      phrase_in_niche(run, insert(:niche, run: run), %{volume: cut_off(:skip_below) * multiple - 1, cpc: "0.25"})
    end)

    :ok = perform_job(RecommendNiches, %{run_id: run.id})
    %RunStep{result: first_result, output: first_output} = step(run, 7)

    run |> step(7) |> RunStep.reset_changeset() |> Repo.update!()
    run |> Repo.reload!() |> Ecto.Changeset.change(status: :running) |> Repo.update!()

    :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %RunStep{status: :done, result: ^first_result, output: ^first_output} = step(run, 7)
  end

  test "after step 7 the run awaits a niche choice and no step is enqueued" do
    run = insert(:run, steps: build_run_steps(done_through(6)))
    phrase_in_niche(run, insert(:niche, run: run), %{volume: cut_off(:skip_below), cpc: "1.00"})

    :ok = perform_job(RecommendNiches, %{run_id: run.id})

    assert %Run{status: :awaiting_choice} = Repo.reload!(run)
    assert all_enqueued() == []
  end

  @tag :capture_log
  test "a run without proposed niches fails the step with a readable reason on the last attempt" do
    run = insert(:run, steps: build_run_steps(done_through(6)))
    insert(:niche, run: run, status: :rejected)

    assert {:cancel, "No Niche left to judge"} = perform_job(RecommendNiches, %{run_id: run.id}, attempt: 3)

    assert %RunStep{status: :failed, error: "No Niche left to judge"} = step(run, 7)
    assert %Run{status: :failed} = Repo.reload!(run)
  end

  test "a Step 7 job, which calls no outside service, is stopped after 5 minutes" do
    assert RecommendNiches.timeout(%Oban.Job{}) == to_timeout(minute: 5)
  end

  defp phrase_in_niche(run, niche, metrics) do
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza do oceny"))

    insert(:metrics,
      phrase: phrase,
      location_code: run.location_code,
      search_volume: metrics.volume,
      cpc: metrics.cpc && Decimal.new(metrics.cpc)
    )

    insert(:run_phrase, run: run, phrase: phrase, niche: niche, status: Map.get(metrics, :status, :kept))
  end

  defp labels(page_type, count), do: Enum.map(1..count, &%{"position" => &1, "page_type" => page_type})

  defp run_niches(run) do
    Niche
    |> from(as: :niche)
    |> where([niche: niche], niche.run_id == ^run.id)
    |> order_by([niche: niche], asc: niche.id)
    |> Repo.all()
  end

  defp cut_off(key), do: :dirmoon |> Application.fetch_env!(Niches) |> Keyword.fetch!(key)

  defp done_through(last_number), do: Map.new(1..last_number, &{&1, :done})

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)
end
