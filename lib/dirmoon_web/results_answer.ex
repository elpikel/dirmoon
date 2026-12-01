defmodule DirmoonWeb.ResultsAnswer do
  @moduledoc """
  The words of the results screen's Answer (`Dirmoon.Niches.answer/2`),
  built from its counts, never by the LLM: the headline answering "does
  anyone search for this?", the three facts behind it (the first naming the
  place the Demand is for) and, when no topic is left, the line saying so.
  """

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Format
  alias Dirmoon.Research.Run
  alias DirmoonWeb.RunDisplay

  @good_news "Yes, people search for this"
  @headline_parts %{
    none: %{good_news: nil, rest: "Almost nobody searches for this."},
    some: %{good_news: @good_news, rest: ", but not many."},
    many: %{good_news: @good_news, rest: "."},
    no_niches: %{good_news: nil, rest: "No topic left."}
  }

  @weak_holders "mostly " <> SerpAssessment.weak_page_types_phrase(:and, :plural)
  @not_checked "I didn't check Google's first page for any topic."
  @first_page_rule "Topics whose first page is #{@weak_holders}, which a business's page usually beats."
  @no_niches_note "There is no topic left. Every search I found, and why I left some out, is in the other views."

  @time_forms %{one: "time", other: "times"}
  @niche_forms %{one: "topic", other: "topics"}
  @phrase_forms %{one: "search", other: "searches"}

  @doc "The headline of an Answer, by its band."
  def headline(answer) do
    %{good_news: good_news, rest: rest} = headline_parts(answer)
    "#{good_news}#{rest}"
  end

  @doc """
  The headline of an Answer in two parts: the clause that is good news
  ("Yes, people search for this", nil when the answer isn't a yes) and the
  rest after it.
  """
  def headline_parts(%{band: band}), do: Map.fetch!(@headline_parts, band)

  @doc """
  The line under the headline of an Answer with no Niche on offer, saying
  where the searches are; nil for any other Answer.
  """
  def no_niches_note(%{band: :no_niches}), do: @no_niches_note
  def no_niches_note(_answer), do: nil

  @doc """
  The three facts behind the Answer, each `%{id:, question:, value:, note:}`:
  the Demand in the place the run is judged on (the run's city, its country
  or, with no country, the whole world), the ad click price of the most typed
  search and the topics whose first page is weak.
  """
  def facts(answer, %Run{} = run) do
    [demand_fact(answer, run), value_fact(answer.top_phrase), first_page_fact(answer)]
  end

  defp demand_fact(%{demand: 0, place: place}, run) do
    %{
      id: :demand,
      question: demand_question(),
      value: "Too few to measure",
      note: "#{RunDisplay.place_phrase(place, run)} · Google can't measure even one search a month about your idea."
    }
  end

  defp demand_fact(%{demand: demand, place: place, phrases: phrases, niches: niches}, run) do
    %{
      id: :demand,
      question: demand_question(),
      value: "#{times(demand)} a month",
      note:
        "#{RunDisplay.place_phrase(place, run)} · #{Format.integer(phrases)} different " <>
          "#{Format.plural(phrases, @phrase_forms)} in #{niches} #{Format.plural(niches, @niche_forms)}. " <>
          "Near-identical searches are counted once."
    }
  end

  defp value_fact(%{phrase: phrase, cpc: %Decimal{} = cpc, currency: currency}) do
    %{
      id: :value,
      question: "Is a visitor worth money?",
      value: "#{Format.money(cpc, currency)} a click",
      note: "Ad click price of “#{phrase}”, the most typed search."
    }
  end

  defp value_fact(%{phrase: phrase}) do
    %{
      id: :value,
      question: "Is a visitor worth money?",
      value: "No ads",
      note: "Nobody pays Google for ads on “#{phrase}”, the most typed search."
    }
  end

  defp value_fact(nil) do
    %{
      id: :value,
      question: "Is a visitor worth money?",
      value: "No searches",
      note: "No measured search to price."
    }
  end

  defp first_page_fact(%{checked: 0}) do
    %{id: :first_page, question: first_page_question(), value: "Not checked", note: @not_checked}
  end

  defp first_page_fact(%{checked: checked, weak: weak}) do
    %{
      id: :first_page,
      question: first_page_question(),
      value: first_page_value(checked, weak),
      note: @first_page_rule
    }
  end

  defp first_page_value(1, 0), do: "Not on the one topic I checked"
  defp first_page_value(1, 1), do: "On the one topic I checked"
  defp first_page_value(checked, weak), do: "On #{weak} of #{checked} #{Format.plural(checked, @niche_forms)}"

  defp demand_question, do: "Does anyone search for it?"

  defp first_page_question, do: "Can you get onto Google's first page?"

  defp times(count), do: "#{Format.integer(count)} #{Format.plural(count, @time_forms)}"
end
