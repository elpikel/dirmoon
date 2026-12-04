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
    none: %{good_news: nil, rest: "Google shows almost no searches for this."},
    some: %{good_news: @good_news, rest: ", but not many."},
    many: %{good_news: @good_news, rest: "."},
    no_niches: %{good_news: nil, rest: "Nothing is left to choose from."}
  }

  @weak_holders "mostly " <> SerpAssessment.weak_page_types_phrase(:and, :plural)
  @not_checked "I didn't check Google's first page for any of them."
  @first_page_rule "I count it as easy when Google's first page for it is #{@weak_holders}, which a business's page usually beats. A new site still needs months to get there."
  @no_niches_note "Nothing is left to choose from. Every search I found, and why I left some out, is in the other views."

  @time_forms %{one: "time", other: "times"}
  @value_question "Is a visitor worth money?"
  @demand_answers %{none: "Very few: ", some: "Yes, but not many: ", many: "Yes: "}
  @test_guide_path "/guides/how-to-test-a-business-idea"
  @test_guide_label "How to test a business idea"
  @checked_forms %{one: "search", other: "searches"}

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

  @doc """
  What the Answer has to add so it isn't read as more than it is, in the
  order shown, each `%{id:, text:}` with a `link` (`%{label:, path:}`) when
  it sends the reader somewhere; none when no Niche is on offer:

    * `:city_without_figures`: the run names a city but is judged on its
      country, because Google has no figures for the city;
    * `:map`: for some of the checked searches Google shows a map of local
      businesses, where a web page alone doesn't appear;
    * `:other_ways`: with almost no searches, that this doesn't prove the
      idea bad, and other ways to test it;
    * `:limits`: with searches, what they still can't tell.
  """
  def notes(%{band: :no_niches}, %Run{}), do: []

  def notes(answer, %Run{} = run) do
    Enum.reject([city_note(answer, run), map_note(answer.map), other_ways_or_limits(answer)], &is_nil/1)
  end

  defp city_note(%{place: :country}, %Run{city: city} = run) when is_binary(city) do
    %{
      id: :city_without_figures,
      text:
        "Google has no figures for #{city}, so these are the searches #{RunDisplay.place_phrase(:country, run)}. " <>
          "Only some of them come from #{city}."
    }
  end

  defp city_note(_answer, _run), do: nil

  defp map_note(%{with_map: 0}), do: nil

  defp map_note(%{checked: checked, with_map: with_map}) do
    %{
      id: :map,
      text:
        "#{map_scope(checked, with_map)}, Google also shows a map of local businesses. People often pick a business from that map before they read the " <>
          "results, and a web page alone won't put you on it: you need a free Google Business Profile, and reviews on it."
    }
  end

  @doc """
  For how many of the `checked` searches Google shows a map, as the start
  of a sentence: "For 3 of the 5 searches I checked", "For every search I
  checked", "For the search I checked".
  """
  def map_scope(1, 1), do: "For the search I checked"
  def map_scope(checked, checked), do: "For every search I checked"

  def map_scope(checked, with_map),
    do: "For #{with_map} of the #{Format.integer(checked)} #{Format.plural(checked, @checked_forms)} I checked"

  defp other_ways_or_limits(%{band: :none}) do
    %{
      id: :other_ways,
      text:
        "Few searches don't prove the idea is bad. It may be new, so people don't know what to type yet. " <>
          "Or its customers may not start on Google: they ask friends, see it on social media, buy on a marketplace, " <>
          "or are companies you would have to contact yourself. Before you drop it, test it another way: " <>
          "talk to people who have the problem, put the offer on one page and show it where they already gather, " <>
          "or sell the first one by hand.",
      link: %{label: @test_guide_label, path: @test_guide_path}
    }
  end

  defp other_ways_or_limits(_some_or_many) do
    %{
      id: :limits,
      text:
        "What this can't tell you: it counts what people type into Google today. It doesn't see customers who find " <>
          "a business another way, such as recommendations, social media or marketplaces, and it can't tell " <>
          "whether they would buy from you. To check that, test the idea with real people before you build it.",
      link: %{label: @test_guide_label, path: @test_guide_path}
    }
  end

  defp demand_fact(%{demand: 0, place: place}, run) do
    %{
      id: :demand,
      question: demand_question(),
      value: "Almost none: too few for Google to measure",
      note:
        "#{RunDisplay.place_phrase(place, run)} · Google's figures show no searches a month about your idea. " <>
          "They are rounded, so a few may still happen."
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
