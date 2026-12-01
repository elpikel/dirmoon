defmodule DirmoonWeb.StepProgress do
  @moduledoc """
  How far a running Step has got, as the run screen (`DirmoonWeb.RunLive`)
  shows it under the Step: a short plain line built from the numbers the
  Step stored (`Dirmoon.Research.report_progress/3`), never stored as copy,
  never written by the LLM and never repeating the Step's name, and the
  sentences saying what the Step involves (`activities/1`), which the
  browser shows one after the other (`RunLive`'s `.Activities` hook).

  Countable work gets `done` and `total` for its bar. Work that can't be
  counted gets a bar filled against how long the Step usually takes
  (`typical_seconds`, from `Dirmoon.Research.typical_step_seconds/1`),
  held at 95% until the Step really ends, with "usually about …" and the
  time so far; with no earlier Step to go by, the bar sweeps without a
  value. The browser keeps the time, the words and the bar moving
  (`RunLive`'s `.Elapsed` hook) by the same rules as `timing/2` and
  `time_percent/2`.
  """

  alias Dirmoon.Competition
  alias Dirmoon.Format
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.Steps

  @time_percent_cap 95
  @overrun_words "taking longer than usual, still working"
  @activities %{
    seeds: [
      "I'm reading your description",
      "I'm guessing what your customers might type into Google",
      "I'm writing down the questions your customers ask",
      "I'm writing it all in your market's language"
    ],
    expansion: [
      "I'm asking Google what people really type, starting from those ideas",
      "I'm keeping how many times a month people type each one",
      "I'm setting aside any idea Google can't count"
    ],
    volumes: [
      "I'm checking how many times a month people type each search",
      "I'm checking what businesses pay Google for one ad click",
      "I'm looking at how each search changed over the last 12 months",
      "I'm leaving out searches Google can't count"
    ],
    filter_and_group: [
      "I'm reading every search",
      "I'm leaving out searches that don't fit your business",
      "I'm counting searches spelled differently only once",
      "I'm keeping one of the searches Google counts as the same",
      "I'm putting searches that mean the same thing together",
      "I'm naming each topic in plain words",
      "I'm writing what the people searching want"
    ],
    competition: [
      "I'm reading the top ten results Google shows for each search",
      "I'm working out what kind of site holds each place",
      "I'm counting how many places go to businesses like yours",
      "I'm counting how many go to guides, forums and directories, which a good page can beat"
    ],
    current_positions: [
      "I'm asking Google which searches your site already ranks for",
      "I'm looking for your site on the first pages I read",
      "I'm noting how high your site ranks for each search, and with which page",
      "I'm counting the searches where your site is at places 8 to 20"
    ],
    recommendations: [
      "I'm comparing how often people search each topic with how hard its first page is",
      "I'm putting each topic into go for, harder or skip"
    ]
  }
  @phrase_forms %{one: "search", other: "searches"}
  @seed_forms %{one: "starting idea", other: "starting ideas"}

  @doc """
  The progress of the run's Step while both the run and the Step are
  running, else `nil` (a stopped run can keep a Step marked running whose
  job was waiting to retry; it shows no progress):
  `%{line:, activities:, done:, total:, started_at:, typical_seconds:}`:
  `line` the count or size of the work (`nil` when there is none to
  give), `activities` what the Step involves (`activities/1`), `done` and
  `total` set only for countable work, `started_at` and `typical_seconds`
  (the Step's usual time in seconds, or `nil`) only for the rest.
  """
  def view(%Run{status: :running} = run, %RunStep{status: :running, number: number} = step, typical_seconds) do
    %{key: key} = Steps.get!(number)
    activities = activities(key)

    case counted(run, %{key: key, progress: step.progress || %{}}) do
      %{line: line, done: done, total: total} ->
        %{line: line, activities: activities, done: done, total: total, started_at: nil, typical_seconds: nil}

      line ->
        %{
          line: line,
          activities: activities,
          done: nil,
          total: nil,
          started_at: step.started_at,
          typical_seconds: typical_seconds
        }
    end
  end

  def view(_run, _step_not_running, _typical_seconds), do: nil

  @doc """
  The short first-person sentences saying what a Step involves, in the
  order the browser shows them one after the other while it runs. They
  say what the work is made of, never which part is done: one call can't
  tell.
  """
  def activities(step_key), do: Map.fetch!(@activities, step_key)

  @doc "The share of the counted work done, 0–100, for the progress bar."
  def percent(%{done: done, total: total}) when is_integer(done) and is_integer(total) and total > 0,
    do: min(round(done * 100 / total), 100)

  def percent(_nothing_to_count), do: 0

  @doc """
  The bar's fill, 0–#{@time_percent_cap}, for work timed against its usual
  time: the share of `typical_seconds` gone since `started_at`, held at
  #{@time_percent_cap} so it never looks finished before it is.
  """
  def time_percent(%{started_at: %DateTime{} = started_at, typical_seconds: typical_seconds}, %DateTime{} = now)
      when is_integer(typical_seconds) and typical_seconds > 0 do
    min(div(seconds_since(started_at, now) * 100, typical_seconds), @time_percent_cap)
  end

  @doc """
  What to expect, for work that can't be counted: "usually about 2 min ·
  42 s so far", "taking longer than usual, still working · 3 min 10 s so
  far" once past its usual time, or only "42 s so far" with no usual time.
  """
  def timing(%{started_at: %DateTime{} = started_at, typical_seconds: nil}, %DateTime{} = now),
    do: so_far(started_at, now)

  def timing(%{started_at: %DateTime{} = started_at, typical_seconds: typical_seconds}, %DateTime{} = now) do
    if seconds_since(started_at, now) > typical_seconds do
      "#{@overrun_words} · #{so_far(started_at, now)}"
    else
      "#{usual_words(typical_seconds)} · #{so_far(started_at, now)}"
    end
  end

  @doc ~s(The words for a usual time: "usually about 40 s", "usually about 2 min", "usually about 1 h 05 min".)
  def usual_words(typical_seconds) when is_integer(typical_seconds) do
    cond do
      typical_seconds < 60 -> "usually about #{max(round(typical_seconds / 5) * 5, 5)} s"
      typical_seconds < 3600 -> "usually about #{round(typical_seconds / 60)} min"
      true -> "usually about #{div(typical_seconds, 3600)} h #{two_digits(div(rem(typical_seconds, 3600), 60))} min"
    end
  end

  @doc "The words the browser shows once the usual time has passed."
  def overrun_words, do: @overrun_words

  @doc "The highest fill of a bar timed against the usual time."
  def time_percent_cap, do: @time_percent_cap

  @doc """
  How long something has been running, from `started_at` to `now`, in
  plain units: "42 s", "3 min 05 s", "1 h 02 min".
  """
  def elapsed(%DateTime{} = started_at, %DateTime{} = now) do
    seconds = seconds_since(started_at, now)

    cond do
      seconds < 60 -> "#{seconds} s"
      seconds < 3600 -> "#{div(seconds, 60)} min #{two_digits(rem(seconds, 60))} s"
      true -> "#{div(seconds, 3600)} h #{two_digits(div(rem(seconds, 3600), 60))} min"
    end
  end

  defp so_far(started_at, now), do: "#{elapsed(started_at, now)} so far"

  defp seconds_since(started_at, now), do: max(DateTime.diff(now, started_at), 0)

  defp counted(_run, %{key: :expansion, progress: %{"done" => done, "total" => total}}) do
    %{
      line: "#{Format.integer(done)} of #{Format.integer(total)} #{Format.plural(total, @seed_forms)} looked up",
      done: done,
      total: total
    }
  end

  defp counted(run, %{key: :volumes, progress: %{"done" => done, "total" => total} = progress}) do
    %{
      line:
        "#{Format.integer(done)} of #{Format.integer(total)} #{Format.plural(total, @phrase_forms)} counted" <>
          place_words(run, progress["place"]),
      done: done,
      total: total
    }
  end

  defp counted(_run, %{key: :competition, progress: %{"done" => done, "total" => total}}) do
    %{line: Competition.checked_line(done, total), done: done, total: total}
  end

  defp counted(_run, %{key: :filter_and_group, progress: %{"total" => total}}) do
    "#{Format.integer(total)} #{Format.plural(total, @phrase_forms)} to sort"
  end

  defp counted(_run, _nothing_counted), do: nil

  defp place_words(run, "city"), do: " in #{run.city}"
  defp place_words(_run, "world"), do: " worldwide"
  defp place_words(%Run{country_name: country_name}, "country"), do: " in #{country_name}"
  defp place_words(_run, _no_place), do: ""

  defp two_digits(number), do: number |> Integer.to_string() |> String.pad_leading(2, "0")
end
