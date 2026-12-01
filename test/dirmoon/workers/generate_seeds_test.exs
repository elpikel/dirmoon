defmodule Dirmoon.Workers.GenerateSeedsTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Mox

  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Pipeline
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Workers.ExpandPhrases
  alias Dirmoon.Workers.GenerateSeeds

  test "step 1 is done with the counts of seeds and questions and stores them as its output" do
    run = insert(:run, steps: build_run_steps())
    seeds = seed_list(18)
    questions = Enum.map(1..12, &"Pytanie klienta #{&1}?")

    expect(Dirmoon.LLMMock, :structured, 1, fn %{task: :seeds} ->
      {:ok, %{"seeds" => seeds, "questions" => questions}, Decimal.new("0.003")}
    end)

    assert :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{status: :done, result: "18 starting searches, 12 customer questions", output: output} = step(run, 1)
    assert output == %{"seeds" => seeds, "questions" => questions}
  end

  test "seeds are trimmed, lowercased and deduplicated, and blanks are dropped" do
    run = insert(:run, steps: build_run_steps())
    messy_seeds = ["  Hotel Dla Psów ", "hotel dla psów", "", "   " | seed_list(10)]

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      {:ok, %{"seeds" => messy_seeds, "questions" => [" Ile to kosztuje? ", "Ile to kosztuje?", ""]},
       Decimal.new("0.003")}
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{result: "11 starting searches, 1 customer question", output: output} = step(run, 1)
    assert output == %{"seeds" => ["hotel dla psów" | seed_list(10)], "questions" => ["Ile to kosztuje?"]}
  end

  test "more than twenty seeds keep the first twenty" do
    run = insert(:run, steps: build_run_steps())

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      {:ok, %{"seeds" => seed_list(24), "questions" => ["Gdzie?", "Kiedy?", "Ile?"]}, Decimal.new("0.003")}
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{result: "20 starting searches, 3 customer questions", output: %{"seeds" => seeds}} = step(run, 1)
    assert seeds == seed_list(20)
  end

  test "the prompt asks for city variants when the run has a city" do
    run = insert(:run, city: "Gdańsk", steps: build_run_steps())
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, input: %{city: "Gdańsk"}}}
    assert prompt =~ "Add variants with the city's name (e.g. “… gdańsk”)"
  end

  test "the prompt asks for no city variants when the run has no city" do
    run = insert(:run, city: nil, steps: build_run_steps())
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, input: %{city: nil}}}
    refute prompt =~ "city's name"
  end

  test "the prompt asks for seeds and customer questions in the run's market language" do
    run = insert(:run, language_code: "pl", steps: build_run_steps())
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, system: system}}
    assert prompt =~ "Market language: Polish."
    assert prompt =~ "the way customers type them into Google, written in Polish."
    assert prompt =~ "the questions this business's customers ask, written in Polish."
    assert system =~ "in the language of the business's market"
  end

  test "the prompt names the run's country and language for a market outside Poland" do
    run =
      insert(:run,
        country_code: "BR",
        country_name: "Brazil",
        language_code: "pt",
        language_name: "Portuguese",
        location_code: 2076,
        steps: build_run_steps()
      )

    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "Country: Brazil. Market language: Portuguese."
    assert prompt =~ "written in Portuguese."
  end

  test "the prompt of a whole-world run names the whole world as its market, with no country" do
    run = insert(:whole_world_run, steps: build_run_steps())
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "Market: the whole world, no single country. Market language: English."
    refute prompt =~ "Country:"
  end

  test "the prompt states the mode and the domain of an existing site" do
    run = insert(:run, mode: :existing_site, domain: "psiehotele.example", steps: build_run_steps())
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      valid_answer()
    end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_received {:llm_request, %{task: :seeds, prompt: prompt}}
    assert prompt =~ "existing site"
    assert prompt =~ "psiehotele.example"
  end

  test "the expansion step is enqueued after the seeds are generated" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> valid_answer() end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
  end

  test "the LLM call is recorded with its cost and is not repeated for the same run" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> valid_answer() end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})
    run |> step(1) |> RunStep.reset_changeset() |> Repo.update!()

    assert :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{status: :done, output: %{"seeds" => seeds}} = step(run, 1)
    assert seeds == seed_list(10)
    assert [%ApiRequest{service: "llm", operation: "seeds", cost: cost}] = Repo.all(ApiRequest)
    assert Decimal.equal?(cost, Decimal.new("0.003"))
  end

  test "step 1 writes only its own output and the LLM request record" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> valid_answer() end)

    :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert Enum.map(2..8, &step(run, &1).output) == List.duplicate(nil, 7)
    assert Repo.aggregate(ApiRequest, :count) == 1
  end

  @tag :capture_log
  test "without an LLM provider the step and the run fail with a readable reason and nothing is enqueued" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> {:error, :llm_not_configured} end)

    assert {:cancel, :llm_not_configured} = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{status: :failed, error: "No OpenAI API key"} = step(run, 1)
    assert %Run{status: :failed} = Repo.get!(Run, run.id)
    assert Enum.map(2..8, &step(run, &1).status) == List.duplicate(:waiting, 7)
    assert all_enqueued() == []
  end

  @tag :capture_log
  test "too few seeds before the last attempt return an error and record no LLM request" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> too_few_seeds_answer() end)

    assert {:error, "The AI gave too few starting searches"} =
             perform_job(GenerateSeeds, %{run_id: run.id}, attempt: 1)

    assert %Run{status: :running} = Repo.get!(Run, run.id)
    assert Repo.all(ApiRequest) == []
  end

  @tag :capture_log
  test "a retry after too few seeds asks the LLM again and records only the valid answer" do
    run = insert(:run, steps: build_run_steps())

    Dirmoon.LLMMock
    |> expect(:structured, 1, fn _request -> too_few_seeds_answer() end)
    |> expect(:structured, 1, fn _request -> valid_answer() end)

    {:error, _reason} = perform_job(GenerateSeeds, %{run_id: run.id}, attempt: 1)

    assert :ok = perform_job(GenerateSeeds, %{run_id: run.id}, attempt: 2)

    assert %RunStep{status: :done, output: %{"seeds" => seeds}} = step(run, 1)
    assert seeds == seed_list(10)
    assert [%ApiRequest{operation: "seeds"}] = Repo.all(ApiRequest)
  end

  @tag :capture_log
  test "resuming a run whose seeds failed on the last attempt asks the LLM again" do
    run = insert(:run, steps: build_run_steps())

    Dirmoon.LLMMock
    |> expect(:structured, 1, fn _request -> too_few_seeds_answer() end)
    |> expect(:structured, 1, fn _request -> valid_answer() end)

    {:cancel, _reason} = perform_job(GenerateSeeds, %{run_id: run.id}, attempt: 3)
    :ok = Pipeline.resume(Repo.get!(Run, run.id))

    assert_enqueued(worker: GenerateSeeds, args: %{run_id: run.id})
    assert :ok = perform_job(GenerateSeeds, %{run_id: run.id})

    assert %RunStep{status: :done, output: %{"seeds" => seeds}} = step(run, 1)
    assert seeds == seed_list(10)
  end

  @tag :capture_log
  test "too few seeds on the last attempt fail the step and the run" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> too_few_seeds_answer() end)

    assert {:cancel, "The AI gave too few starting searches"} =
             perform_job(GenerateSeeds, %{run_id: run.id}, attempt: 3)

    assert %RunStep{status: :failed, error: "The AI gave too few starting searches"} = step(run, 1)
    assert %Run{status: :failed} = Repo.get!(Run, run.id)
    assert all_enqueued() == []
  end

  test "a Step 1 job is stopped after 10 minutes, twice its one LLM request at most" do
    assert GenerateSeeds.timeout(%Oban.Job{}) == to_timeout(minute: 10)
  end

  defp seed_list(count), do: Enum.map(1..count, &"seed phrase #{&1}")

  defp valid_answer do
    {:ok, %{"seeds" => seed_list(10), "questions" => ["Ile kosztuje hotel dla psa?"]}, Decimal.new("0.003")}
  end

  defp too_few_seeds_answer do
    {:ok, %{"seeds" => [" Hotel dla psów", "hotel dla psów", "hotel dla kota"], "questions" => []}, Decimal.new("0.003")}
  end

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)
end
