defmodule DirmoonWeb.StepProgressTest do
  use ExUnit.Case, async: true

  import Dirmoon.Factory

  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.Steps
  alias DirmoonWeb.StepProgress

  test "every shown Step says what it involves in more than one sentence, none of them its name" do
    for %{key: key, name: name} <- Steps.shown() do
      activities = StepProgress.activities(key)

      assert [_first, _second | _more] = activities

      for activity <- activities do
        refute String.downcase(activity) =~ String.downcase(name)
        refute activity =~ ~r/\b(LLM|model|API|niche|phrase|cost)\b/i
      end
    end
  end

  test "a running Step with nothing counted has no count line, only what it involves and its timing" do
    started_at = ~U[2026-12-01 10:00:00Z]

    for %{number: number, key: key} <- Steps.shown() do
      step = %RunStep{number: number, status: :running, started_at: started_at}

      assert StepProgress.view(build(:run), step, 90) == %{
               line: nil,
               activities: StepProgress.activities(key),
               done: nil,
               total: nil,
               started_at: started_at,
               typical_seconds: 90
             }
    end
  end

  test "no count line repeats its Step's name" do
    run = build(:run)

    for {number, progress} <- [
          {2, %{"done" => 1, "total" => 2}},
          {3, %{"done" => 1, "total" => 2, "place" => "country"}},
          {5, %{"done" => 1, "total" => 2}}
        ] do
      %{line: line} = StepProgress.view(run, %RunStep{number: number, status: :running, progress: progress}, nil)
      refute String.downcase(line) =~ String.downcase(Steps.get!(number).name)
    end
  end

  test "counted work without a place says nothing about a place" do
    step = %RunStep{number: 3, status: :running, progress: %{"done" => 1, "total" => 2}}

    assert %{line: "1 of 2 searches counted", done: 1, total: 2} = StepProgress.view(build(:run), step, nil)
  end

  test "counts agree with one item" do
    run = build(:run)

    assert %{line: "0 of 1 starting idea looked up"} =
             StepProgress.view(run, %RunStep{number: 2, status: :running, progress: %{"done" => 0, "total" => 1}}, nil)
  end

  test "Step 4 gives no count line: the run screen's list of searches says how many there are" do
    assert %{line: nil} =
             StepProgress.view(build(:run), %RunStep{number: 4, status: :running, progress: %{"total" => 412}}, nil)
  end

  test "a Step that isn't running, or of a run that isn't running, has no progress" do
    assert StepProgress.view(build(:run), %RunStep{number: 2, status: :done}, nil) == nil
    assert StepProgress.view(build(:run, status: :stopped), %RunStep{number: 2, status: :running}, nil) == nil
  end

  test "the share of counted work done is a whole percent, at most 100, and 0 with nothing to count" do
    assert StepProgress.percent(%{done: 1, total: 3}) == 33
    assert StepProgress.percent(%{done: 5, total: 3}) == 100
    assert StepProgress.percent(%{done: 0, total: 0}) == 0
    assert StepProgress.percent(%{done: nil, total: nil}) == 0
  end

  test "a bar timed against the usual time fills with the time gone and holds at 95" do
    progress = %{started_at: ~U[2026-12-01 10:00:00Z], typical_seconds: 120}

    assert StepProgress.time_percent(progress, ~U[2026-12-01 10:01:00Z]) == 50
    assert StepProgress.time_percent(progress, ~U[2026-12-01 10:05:00Z]) == 95
    assert StepProgress.time_percent_cap() == 95
  end

  test "the timing says the usual time and the time so far, then that it takes longer, or only the time so far" do
    started_at = ~U[2026-12-01 10:00:00Z]

    assert StepProgress.timing(%{started_at: started_at, typical_seconds: 120}, ~U[2026-12-01 10:00:42Z]) ==
             "usually about 2 min · 42 s so far"

    assert StepProgress.timing(%{started_at: started_at, typical_seconds: 120}, ~U[2026-12-01 10:03:10Z]) ==
             "taking longer than usual, still working · 3 min 10 s so far"

    assert StepProgress.timing(%{started_at: started_at, typical_seconds: nil}, ~U[2026-12-01 10:00:42Z]) ==
             "42 s so far"

    assert StepProgress.overrun_words() == "taking longer than usual, still working"
  end

  test "a usual time reads in rounded seconds, minutes or hours" do
    assert StepProgress.usual_words(2) == "usually about 5 s"
    assert StepProgress.usual_words(43) == "usually about 45 s"
    assert StepProgress.usual_words(150) == "usually about 3 min"
    assert StepProgress.usual_words(3900) == "usually about 1 h 05 min"
  end

  test "the time running reads in seconds, then minutes, then hours" do
    started_at = ~U[2026-12-01 10:00:00Z]

    assert StepProgress.elapsed(started_at, ~U[2026-12-01 10:00:42Z]) == "42 s"
    assert StepProgress.elapsed(started_at, ~U[2026-12-01 10:03:05Z]) == "3 min 05 s"
    assert StepProgress.elapsed(started_at, ~U[2026-12-01 11:02:59Z]) == "1 h 02 min"
    assert StepProgress.elapsed(started_at, ~U[2026-12-01 09:59:00Z]) == "0 s"
  end
end
