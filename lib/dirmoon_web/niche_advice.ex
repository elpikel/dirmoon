defmodule DirmoonWeb.NicheAdvice do
  @moduledoc """
  What the results screen tells a business owner about a Niche in plain
  words: a short label from its Recommendation and the reasons behind it (how
  many people search and who answers on Google's first page today); the
  one-sentence verdict that opens a Niche's
  page (`verdict/2`); the heading the results give the Start Here Niche
  (`start_here_heading/1`); and the months people search most (`season/1`). Built
  from the Niche summary, never by the LLM.
  """

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Format
  alias Dirmoon.Research.Run
  alias DirmoonWeb.RunDisplay

  @time_forms %{one: "time", other: "times"}
  @result_forms %{one: "result", other: "results"}
  @weak_forms %{
    one: "is a " <> SerpAssessment.weak_page_types_phrase(:or, :singular),
    other: "are " <> SerpAssessment.weak_page_types_phrase(:or, :plural)
  }
  @direct_forms %{one: "is a business like yours", other: "are businesses like yours"}

  @verdict_meanings %{
    weak: "A good page can get onto it.",
    medium: "Getting onto it is possible, but not at once.",
    strong: "Getting onto it will be hard and slow."
  }

  @verdict_direct_forms %{one: "is a business like yours", other: "are businesses like yours"}
  @other_page_types SerpAssessment.page_types() --
                      [SerpAssessment.direct_competitor() | SerpAssessment.weak_page_types()]
  @skip_ending "A page about it would bring almost no visitors, so I'd skip it."

  @start_here_headings %{
    go: %{
      heading: "Your best chance",
      intro:
        "Of everything people search for about your idea, this is where you're most likely to get customers from Google.",
      repeats_label?: true
    },
    harder: %{
      heading: "Your best chance, though not an easy one",
      intro:
        "None of these is easy to get onto Google's first page. This is the one where you have the most room on Google.",
      repeats_label?: false
    }
  }

  @months_in_a_year 12
  @longest_season 8

  @doc """
  The advice for one Niche summary (`Dirmoon.Niches.list_summaries/1`), from
  its `recommendation`: `kind` is the Recommendation, `label` what it means
  for this Niche and `class` the label's text colour. `demand` and
  `competition` are full sentences.

  Options: `start_here?` marks the Start Here Niche, whose Go label is "Best
  chance".

  Returns `%{kind:, label:, class:, demand:, competition:}`.
  """
  def advice(%{recommendation: recommendation, demand: demand} = summary, options \\ %{}) do
    %{label: label, class: class} = label(summary, Map.get(options, :start_here?, false))

    %{
      kind: recommendation,
      label: label,
      class: class,
      demand: demand(demand),
      competition: competition_reason(summary)
    }
  end

  @doc """
  The one sentence that opens a Niche's page: how many people search for
  it in the place the run is judged on and, for a Go or Harder Niche, who
  holds Google's first page and what that means for a page; for a Skip
  Niche, that a page would bring almost no visitors. `summary` is a Niche
  summary (`Dirmoon.Niches.list_summaries/1`), `run` the run it belongs to.
  """
  def verdict(%{recommendation: :skip} = summary, %Run{} = run), do: "#{demand_clause(summary, run)}. #{@skip_ending}"

  def verdict(summary, %Run{} = run), do: demand_clause(summary, run) <> first_page_clause(summary)

  @doc """
  What the results call the Start Here Niche, from its Recommendation (Go,
  or Harder when no Niche is Go): `heading` names it, `intro` is the plain
  line under it, and `repeats_label?` says whether the heading already says
  what the Niche's label would ("Best chance").

  Returns `%{heading:, intro:, repeats_label?:}`.
  """
  def start_here_heading(%{recommendation: recommendation}) when recommendation in [:go, :harder],
    do: Map.fetch!(@start_here_headings, recommendation)

  @doc """
  When people search most, from a Niche's monthly searches oldest first
  (`Dirmoon.Niches.niche_detail/3`): "March to August", or one month's name.
  Only from a full year (the last twelve months), and only when the year
  clearly has a season: its busiest month has at least twice the searches
  of its quietest, and the months with at least half the busiest month's
  searches follow each other (December to January counts as following) for
  at most eight months. Nil otherwise.
  """
  def season(months) when length(months) >= @months_in_a_year do
    year = Enum.take(months, -@months_in_a_year)
    {lowest, busiest} = year |> Enum.map(& &1.volume) |> Enum.min_max()

    if busiest > 0 and busiest >= 2 * lowest, do: busy_run(year, busiest)
  end

  def season(_shorter_than_a_year), do: nil

  defp label(%{recommendation: :go}, true), do: %{label: "Best chance", class: "text-app-good"}
  defp label(%{recommendation: :go}, _not_start_here), do: %{label: "Good chance", class: "text-app-good"}
  defp label(%{recommendation: :skip}, _start_here?), do: %{label: "Don't spend time on this", class: "text-on-app-muted"}

  defp label(%{recommendation: :harder, competition: nil}, _start_here?),
    do: %{label: "First page not checked", class: "text-on-app-2"}

  defp label(%{recommendation: :harder, competition: %{verdict: :medium}}, _start_here?),
    do: %{label: "Possible, but not at once", class: "text-on-app-2"}

  defp label(%{recommendation: :harder, competition: %{verdict: :strong}}, _start_here?),
    do: %{label: "Hard to get in", class: "text-app-warn"}

  defp demand_clause(%{demand: 0, place: place}, run),
    do:
      "Google's figures show no searches for this #{RunDisplay.place_phrase(place, run)}: fewer than it can measure in a month"

  defp demand_clause(%{demand: demand, place: place}, run),
    do: "People #{RunDisplay.place_phrase(place, run)} search for this about #{times(demand)} a month"

  defp first_page_clause(%{first_page: nil}),
    do: ", but I haven't checked who is on Google's first page, so I can't tell how hard it is to get onto it."

  defp first_page_clause(%{first_page: %{total: 0}, competition: %{verdict: verdict}}),
    do: ", and Google's first page shows no results for these searches. " <> Map.fetch!(@verdict_meanings, verdict)

  defp first_page_clause(%{competition: %{verdict: :weak}}) do
    ", and most of Google's first page is #{SerpAssessment.weak_page_types_phrase(:and, :plural)}, " <>
      "not businesses like yours. " <> Map.fetch!(@verdict_meanings, :weak)
  end

  defp first_page_clause(%{first_page: %{direct: 0, other: other, total: total}, competition: %{verdict: verdict}}) do
    ", but #{other_page_types_phrase()} hold #{other} of the #{results(total)} on Google's first page. " <>
      Map.fetch!(@verdict_meanings, verdict)
  end

  defp first_page_clause(%{first_page: %{direct: direct, total: total}, competition: %{verdict: verdict}}) do
    ", but #{direct} of the #{results(total)} on Google's first page #{Format.plural(direct, @verdict_direct_forms)}. " <>
      Map.fetch!(@verdict_meanings, verdict)
  end

  defp other_page_types_phrase,
    do: Enum.map_join(@other_page_types, ", ", &Map.fetch!(SerpAssessment.page_type_plurals(), &1))

  defp results(total), do: "#{Format.integer(total)} #{Format.plural(total, @result_forms)}"

  defp busy_run(year, busiest) do
    busy? = &(&1.volume * 2 >= busiest)

    case Enum.find_index(year, &(not busy?.(&1))) do
      nil -> nil
      quiet_index -> year |> rotate(quiet_index) |> Enum.chunk_by(busy?) |> Enum.filter(&busy?.(hd(&1))) |> season_name()
    end
  end

  defp rotate(months, index), do: Enum.drop(months, index) ++ Enum.take(months, index)

  defp season_name([[only_month]]), do: calendar_month(only_month)

  defp season_name([[first | _rest] = busy_months]) when length(busy_months) <= @longest_season,
    do: "#{calendar_month(first)} to #{calendar_month(List.last(busy_months))}"

  defp season_name(_no_single_short_season), do: nil

  defp calendar_month(%{year: year, month: month}), do: year |> Date.new!(month, 1) |> Calendar.strftime("%B")

  defp demand(0), do: "Google's figures show nobody typing these: fewer searches than it can measure in a month."

  defp demand(demand), do: "People type these searches into Google about #{times(demand)} a month."

  defp competition_reason(%{first_page: nil}), do: "I haven't checked who is on Google's first page for these searches."

  defp competition_reason(%{first_page: %{direct: direct, weak: weak, total: total}, competition: %{verdict: verdict}}) do
    "Of the #{Format.integer(total)} #{Format.plural(total, @result_forms)} I checked on Google's first pages for these searches, " <>
      "#{weak} #{Format.plural(weak, @weak_forms)} and #{direct} #{Format.plural(direct, @direct_forms)}. " <>
      Map.fetch!(@verdict_meanings, verdict)
  end

  defp times(count), do: "#{Format.integer(count)} #{Format.plural(count, @time_forms)}"
end
