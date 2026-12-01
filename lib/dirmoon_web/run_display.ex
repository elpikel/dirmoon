defmodule DirmoonWeb.RunDisplay do
  @moduledoc """
  How a Research Run reads on screen, shared by the run screen (`RunLive`),
  the runs list (`RunsLive`), the results (`ResultsLive`) and its CSV
  export: its short description, Mode, Market, location and status labels, the
  labels of its Steps' statuses, the colours of competition verdicts, its date, and
  the paths to the run and its results.
  """
  use DirmoonWeb, :verified_routes

  alias Dirmoon.Research.Run

  @short_description_length 48
  @first_page "Google's first page"
  @explained_first_page "Google's first page (the first 10 results it shows)"
  @whole_world "Whole world"
  @countries_named_with_the [
    "Bahamas",
    "Comoros",
    "French Southern and Antarctic Lands",
    "Gambia",
    "Maldives",
    "Netherlands",
    "Philippines",
    "Seychelles"
  ]

  @status_labels %{
    running: "In progress",
    stopped: "Stopped",
    failed: "Failed",
    awaiting_choice: "Done"
  }

  @mode_labels %{
    new_idea: "New idea",
    existing_site: "Existing site"
  }

  @step_status_labels %{
    done: "Done",
    running: "In progress",
    waiting: "Waiting",
    queued: "Waiting",
    skipped: "Skipped",
    failed: "Failed"
  }

  @doc """
  The description's first sentence, cut at a word boundary with an ellipsis
  when it runs longer than #{@short_description_length} characters.
  """
  def short_description(description) when is_binary(description) do
    first_sentence =
      description
      |> String.split(~r/[.!?\n]/u, parts: 2)
      |> hd()
      |> String.trim()

    if String.length(first_sentence) > @short_description_length do
      first_sentence
      |> String.slice(0, @short_description_length)
      |> String.replace(~r/\s+\S*$/u, "")
      |> Kernel.<>("…")
    else
      first_sentence
    end
  end

  @doc """
  The run's city when it has one, then its country name ("Toruń, Poland",
  "Poland"); "Whole world" for a run with no country.
  """
  def location(%Run{city: city} = run) do
    [city, country_label(run)]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(", ")
  end

  @doc """
  Where and in what language the run looks: its location and language
  ("Toruń, Poland · Polish", "Poland · Polish", "Whole world · English"),
  as stored on the run when it started.
  """
  def market(%Run{} = run), do: "#{location(run)} · #{run.language_name}"

  @doc """
  Where the run's searches are counted, as the words after "People" in a
  sentence, for the place it is judged on (`Dirmoon.Phrases.judged_place/1`):
  "in Toruń", "in Poland", "in the United States" or "worldwide".
  """
  def place_phrase(:city, %Run{city: city}), do: "in #{city}"
  def place_phrase(:country, %Run{country_name: country_name}), do: "in #{country_in_sentence(country_name)}"
  def place_phrase(:world, %Run{}), do: "worldwide"

  @doc """
  `text` with its first "Google's first page" saying what that is
  ("Google's first page (the first 10 results it shows)"), for the first
  sentence of a screen that uses the phrase; unchanged without it.
  """
  def explain_first_page(text) when is_binary(text),
    do: String.replace(text, ~r/#{@first_page}(?!s)/u, @explained_first_page, global: false)

  @doc """
  What a whole-world run's figures cover, said where its first pages are
  shown: searches are counted worldwide, but Google's first page is the
  one people in the run's first-page country see. Nil for a country run.
  """
  def whole_world_note(%Run{first_page_country_name: first_page_country_name} = run) do
    if Run.whole_world?(run) do
      "Searches are counted worldwide. The first 10 results Google shows are the ones people in " <>
        "#{country_in_sentence(first_page_country_name)} see."
    end
  end

  @doc """
  A country's name as it reads after "in": "the United States", "the
  Netherlands", "the Bahamas", "Poland". A name starting with "The" keeps
  its article in lower case. Names starting with "United", "Democratic
  Republic" or "Republic of", or ending in "Republic" or "Islands" (a
  trailing parenthetical aside), and a few others, take "the". Only for
  use inside a sentence: the name shown on its own is never changed.
  """
  def country_in_sentence("The " <> name_after_article), do: "the #{name_after_article}"

  def country_in_sentence(name) when is_binary(name) do
    if takes_the?(name), do: "the #{name}", else: name
  end

  @doc """
  The eyebrow line of a run's screens: its short description, country and
  city ("Boat rental · Toruń, Poland", "Boat rental · Whole world").
  """
  def context_line(%Run{description: description} = run) do
    [short_description(description), location(run)]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" · ")
  end

  @doc """
  The label of a run's status ("In progress", "Done"…), one for
  each of `Run.statuses/0`.
  """
  def status_label(status), do: Map.fetch!(@status_labels, status)

  @doc """
  The name of a run's Mode ("New idea", "Existing site").
  """
  def mode_label(mode), do: Map.fetch!(@mode_labels, mode)

  @doc """
  The label of a Step's status ("Done", "In progress", "Waiting"…), one
  for each of `RunStep.statuses/0`; a queued Step reads as waiting.
  """
  def step_status_label(status), do: Map.fetch!(@step_status_labels, status)

  @doc """
  The text colour of a competition verdict in the app: weak in the accent,
  strong in the warning colour, medium in the secondary text colour, an
  unchecked one (nil) muted.
  """
  def verdict_class(:weak), do: "text-app-good"
  def verdict_class(:medium), do: "text-on-app-2"
  def verdict_class(:strong), do: "text-app-warn"
  def verdict_class(nil), do: "text-on-app-muted"

  @doc """
  The day the run started ("3 Nov 2026").
  """
  def date(%Run{inserted_at: inserted_at}), do: Calendar.strftime(inserted_at, "%-d %b %Y")

  @doc """
  Where a run leads: its results once they are ready
  (`Run.results_ready?/1`), else the run screen. Needs the run's Steps.
  """
  def path(%Run{} = run) do
    if Run.results_ready?(run), do: results_path(run), else: ~p"/app/runs/#{run}"
  end

  @doc """
  The path to the run's results screen.
  """
  def results_path(%Run{} = run), do: ~p"/app/runs/#{run}/results"

  defp country_label(%Run{country_name: country_name} = run) do
    if Run.whole_world?(run), do: @whole_world, else: country_name
  end

  defp takes_the?(name) do
    name_without_aside = String.replace(name, ~r/\s*\([^)]*\)$/u, "")

    String.starts_with?(name_without_aside, ["United ", "Democratic Republic", "Republic of"]) or
      String.ends_with?(name_without_aside, [" Republic", " Islands"]) or
      name_without_aside in @countries_named_with_the
  end
end
