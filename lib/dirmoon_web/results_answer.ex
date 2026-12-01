defmodule DirmoonWeb.ResultsAnswer do
  @moduledoc """
  The words of the results screen's Answer (`Dirmoon.Niches.answer/2`),
  built from its counts, never by the LLM: the headline answering "does
  anyone search for this?", the three facts behind it (the first naming the
  place the Demand is for) and, when no topic is left, the line saying so.
  """

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Format
  alias Dirmoon.Niches.ClickValue
  alias Dirmoon.Research.Run
  alias DirmoonWeb.RunDisplay

  @good_news "Yes, people search for this"
  @headline_parts %{
    none: %{good_news: nil, rest: "Almost nobody searches for this."},
    some: %{good_news: @good_news, rest: ", but not many."},
    many: %{good_news: @good_news, rest: "."},
    no_niches: %{good_news: nil, rest: "Nothing is left to choose from."}
  }

  @weak_holders "mostly " <> SerpAssessment.weak_page_types_phrase(:and, :plural)
  @not_checked "I didn't check Google's first page for any of them."
  @first_page_rule "I count it as easy when Google's first page for it is #{@weak_holders}, which a business's page usually beats."
  @no_niches_note "Nothing is left to choose from. Every search I found, and why I left some out, is in the other views."

  @time_forms %{one: "time", other: "times"}
  @value_question "Is a visitor worth money?"
  @demand_answers %{none: "Almost nobody: ", some: "Yes, but not many: ", many: "Yes: "}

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
      value: "Almost nobody: too few to measure",
      note: "#{RunDisplay.place_phrase(place, run)} · Google can't measure even one search a month about your idea."
    }
  end

  defp demand_fact(%{demand: demand, place: place, phrases: phrases, band: band}, run) do
    %{
      id: :demand,
      question: demand_question(),
      value: "#{Map.get(@demand_answers, band, "")}#{times(demand)} a month",
      note:
        "#{RunDisplay.place_phrase(place, run)} · Added up from #{added_up_from(phrases)} about your idea. " <>
          "Near-identical searches are counted once."
    }
  end

  defp value_fact(%{phrase: phrase, cpc: cpc, currency: currency}) do
    %{
      id: :value,
      question: @value_question,
      value: click_value(ClickValue.band(cpc, currency), %{cpc: cpc, currency: currency}),
      note: click_note(cpc, phrase)
    }
  end

  defp value_fact(nil) do
    %{id: :value, question: @value_question, value: "No searches", note: "No measured search to price."}
  end

  defp click_value(:yes, price), do: "Yes: businesses pay #{money(price)} for one click"
  defp click_value(:a_little, price), do: "A little: businesses pay #{money(price)} for one click"
  defp click_value(:hardly, price), do: "Hardly: businesses pay only #{money(price)} for one click"
  defp click_value(:no_ads, _price), do: "No sign of it: nobody pays Google for ads on this"
  defp click_value(:unknown, price), do: "Businesses pay #{money(price)} for one click"

  defp click_note(nil, phrase),
    do:
      "Businesses don't pay Google for ads on “#{phrase}”, the most typed search, so a visitor from it isn't worth money to them yet."

  defp click_note(_cpc, phrase),
    do:
      "What businesses pay Google for one visitor from “#{phrase}”, the most typed search. The more they pay, the more a customer is worth to them."

  defp money(%{cpc: cpc, currency: currency}), do: Format.money(cpc, currency)

  defp added_up_from(1), do: "1 search"
  defp added_up_from(phrases), do: "#{Format.integer(phrases)} different searches"

  defp first_page_fact(%{checked: 0}) do
    %{id: :first_page, question: first_page_question(), value: "I didn't check", note: @not_checked}
  end

  defp first_page_fact(%{checked: checked, weak: weak}) do
    %{
      id: :first_page,
      question: first_page_question(),
      value: first_page_value(checked, weak),
      note: @first_page_rule
    }
  end

  defp first_page_value(1, 0), do: "Not easily: the one I checked is hard"
  defp first_page_value(1, 1), do: "Yes, for the one I checked"
  defp first_page_value(checked, 0), do: "Not easily: none of the #{checked} is easy"
  defp first_page_value(checked, checked), do: "Yes, for all #{checked}"
  defp first_page_value(checked, weak), do: "Yes, for #{weak} of the #{checked}"

  defp demand_question, do: "Does anyone search for it?"

  defp first_page_question, do: "Can you get onto Google's first page, the first 10 results it shows?"

  defp times(count), do: "#{Format.integer(count)} #{Format.plural(count, @time_forms)}"
end
