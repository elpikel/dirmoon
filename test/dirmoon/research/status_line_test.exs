defmodule Dirmoon.Research.StatusLineTest do
  use ExUnit.Case, async: true

  import Dirmoon.Factory

  alias Dirmoon.Research.StatusLine

  test "a run working on Step 1 says it turns the description into seed phrases and questions" do
    run = build(:run, status: :running, steps: build_run_steps(%{1 => :running}))

    assert StatusLine.sentence(run) ==
             "I'm turning the description into starting searches and customer questions."
  end

  test "a run working on Step 2 says it expands the seeds into what people type" do
    run = build(:run, status: :running, steps: build_run_steps(%{1 => :done, 2 => :running}))

    assert StatusLine.sentence(run) ==
             "I'm looking up what people really type into Google, starting from those ideas."
  end

  test "a run working on Step 3 says it checks volumes and CPC" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(2, %{3 => :running})))

    assert StatusLine.sentence(run) ==
             "I'm checking how many times a month people type each search and what businesses pay Google for one ad click."
  end

  test "a run working on Step 4 says it filters and groups the phrases" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(3, %{4 => :running})))

    assert StatusLine.sentence(run) ==
             "I'm leaving out searches that aren't about the business and putting the rest together by what people look for."
  end

  test "a run working on Step 5 says it checks who answers the best phrases and what comes when it is done" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(4, %{5 => :running})))

    refute StatusLine.sentence(run) =~ ~r/step \d/i

    assert StatusLine.sentence(run) ==
             "I'm checking who is in the first 10 results Google shows for the searches people type most. When I'm done, you'll see the answer and your best chance."
  end

  test "a run working on Step 5 with stored progress says how many phrases it has checked" do
    steps =
      Enum.map(build_run_steps(done_through(4, %{5 => :running})), &put_progress(&1, 5, %{"done" => 7, "total" => 30}))

    run = build(:run, status: :running, steps: steps)

    refute StatusLine.sentence(run) =~ ~r/step \d/i

    assert StatusLine.sentence(run) ==
             "I'm checking who is in the first 10 results Google shows for the searches people type most (7 of 30). When I'm done, you'll see the answer and your best chance."
  end

  test "stored progress of another Step doesn't change the sentence" do
    steps =
      Enum.map(build_run_steps(done_through(2, %{3 => :running})), &put_progress(&1, 3, %{"done" => 2, "total" => 9}))

    run = build(:run, status: :running, steps: steps)

    assert StatusLine.sentence(run) ==
             "I'm checking how many times a month people type each search and what businesses pay Google for one ad click."
  end

  test "a run working on Step 6 says it checks where the site is already visible" do
    run = build(:run, status: :running, mode: :existing_site, steps: build_run_steps(done_through(5, %{6 => :running})))

    assert StatusLine.sentence(run) ==
             "I'm checking which searches the site already shows up for on Google."
  end

  test "a run working on Step 7 says it decides for each topic" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(6, %{7 => :running})))

    assert StatusLine.sentence(run) ==
             "For everything people look for, I'm checking two things: do enough people search for it, and can you get into the first 10 results Google shows."
  end

  test "a stored run working on Step 8, running or queued, only says it works on the research" do
    for status <- [:running, :queued] do
      run = build(:run, status: :running, steps: build_run_steps(done_through(7, %{8 => status})))

      assert StatusLine.current_step(run) == nil
      assert StatusLine.sentence(run) == "I'm working on the research."
    end
  end

  test "a stored run that failed in Step 8 says the research failed, naming no Step" do
    steps = Enum.map(build_run_steps(done_through(7, %{8 => :failed})), &put_error(&1, 8, "The model did not answer."))
    run = build(:run, status: :failed, steps: steps)

    assert StatusLine.current_step(run) == nil
    assert StatusLine.sentence(run) == "The research failed."
  end

  test "a stored run stopped while Step 8 waited says it stopped, naming no Step" do
    run = build(:run, status: :stopped, steps: build_run_steps(done_through(7, %{8 => :queued})))

    assert StatusLine.sentence(run) == "I stopped the research. You can resume it."
  end

  test "a running run between Steps talks about the next Step to run" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(2)))

    assert StatusLine.sentence(run) ==
             "I'm checking how many times a month people type each search and what businesses pay Google for one ad click."
  end

  test "a finished run says the answer is ready and points to the results, never to choosing a topic" do
    run = build(:run, status: :awaiting_choice, steps: build_run_steps(done_through(7)))

    assert StatusLine.sentence(run) == "The answer is ready. Open the results."
  end

  test "a stopped run says on which Step it stopped and that it can be resumed" do
    run = build(:run, status: :stopped, steps: build_run_steps(done_through(3)))

    assert StatusLine.sentence(run) ==
             "I stopped the research at step 4. You can resume it."
  end

  test "a failed run names the failed Step but never its stored error, which may be a service's message" do
    for error <- [
          "DataForSEO: Invalid Field: 'keywords'. Keyword text has invalid characters or symbols: 'starbucks reserve ™'.",
          "No OpenAI API key",
          nil
        ] do
      run =
        build(:run,
          status: :failed,
          steps: Enum.map(build_run_steps(%{1 => :done, 2 => :failed}), &put_error(&1, 2, error))
        )

      assert StatusLine.sentence(run) == "Step 2 didn't finish. You can resume it."
    end
  end

  test "a Step that failed for good is named without offering to resume" do
    error = Dirmoon.PlainFailure.step_reason(:no_real_phrases)

    run =
      build(:run,
        status: :failed,
        steps: Enum.map(build_run_steps(%{1 => :done, 2 => :failed}), &put_error(&1, 2, error))
      )

    assert StatusLine.sentence(run) == "Step 2 didn't finish."
  end

  test "the current Step of a running run is the one at work" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(4, %{5 => :running})))

    assert %{number: 5} = StatusLine.current_step(run)
  end

  test "the current Step of a stopped run is the first one not finished" do
    run = build(:run, status: :stopped, steps: build_run_steps(done_through(5, %{6 => :skipped})))

    assert %{number: 7} = StatusLine.current_step(run)
  end

  test "a running run with no Step at work or left to chain says it works on the research" do
    run = build(:run, status: :running, steps: build_run_steps(done_through(7)))

    assert StatusLine.sentence(run) == "I'm working on the research."
  end

  test "a run stopped with no Step left to chain says it stopped and can be resumed" do
    run = build(:run, status: :stopped, steps: build_run_steps(done_through(7)))

    assert StatusLine.sentence(run) == "I stopped the research. You can resume it."
  end

  test "a failed run without a failed Step says the research failed" do
    run = build(:run, status: :failed, steps: build_run_steps(done_through(7)))

    assert StatusLine.sentence(run) == "The research failed."
  end

  test "a new idea run names a failed or stopped Step by its place among the Steps it shows" do
    failed =
      build(:run,
        status: :failed,
        steps: Enum.map(build_run_steps(done_through(5, %{6 => :skipped, 7 => :failed})), &put_error(&1, 7, nil))
      )

    stopped = build(:run, status: :stopped, steps: build_run_steps(done_through(5, %{6 => :skipped})))

    assert StatusLine.sentence(failed) == "Step 6 didn't finish. You can resume it."
    assert StatusLine.sentence(stopped) == "I stopped the research at step 6. You can resume it."
  end

  test "an existing site run keeps its own numbering" do
    run = build(:run, status: :failed, mode: :existing_site, steps: build_run_steps(done_through(6, %{7 => :failed})))

    assert StatusLine.sentence(run) == "Step 7 didn't finish. You can resume it."
  end

  defp done_through(last_number, overrides \\ %{}) do
    1..last_number
    |> Map.new(&{&1, :done})
    |> Map.merge(overrides)
  end

  defp put_error(%{number: number} = step, number, error), do: %{step | error: error}
  defp put_error(step, _number, _error), do: step

  defp put_progress(%{number: number} = step, number, progress), do: %{step | progress: progress}
  defp put_progress(step, _number, _progress), do: step
end
