defmodule DirmoonWeb.ResultsAnswerTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Format
  alias Dirmoon.Niches.ClickValue
  alias Dirmoon.Research.Run
  alias DirmoonWeb.ResultsAnswer

  test "a run whose Demand is below the skip cut-off is answered with almost nobody searches" do
    assert ResultsAnswer.headline(answer(%{band: :none})) == "Google shows almost no searches for this."
  end

  test "a run whose Demand is between the cut-offs is answered with yes, but not many" do
    assert ResultsAnswer.headline(answer(%{band: :some})) == "Yes, people search for this, but not many."
  end

  test "a run whose Demand reaches the many cut-off is answered with yes" do
    assert ResultsAnswer.headline(answer(%{band: :many})) == "Yes, people search for this."
  end

  test "only a yes answer has a good-news clause, the start of its headline" do
    assert ResultsAnswer.headline_parts(answer(%{band: :some})) ==
             %{good_news: "Yes, people search for this", rest: ", but not many."}

    assert ResultsAnswer.headline_parts(answer(%{band: :many})) == %{good_news: "Yes, people search for this", rest: "."}

    assert ResultsAnswer.headline_parts(answer(%{band: :none})) == %{
             good_news: nil,
             rest: "Google shows almost no searches for this."
           }

    assert ResultsAnswer.headline_parts(answer(%{band: :no_niches})) == %{
             good_news: nil,
             rest: "Nothing is left to choose from."
           }
  end

  test "a run with no Niche on offer is answered with no topic left" do
    assert ResultsAnswer.headline(answer(%{band: :no_niches})) == "Nothing is left to choose from."
  end

  test "a run without a Niche on offer gets the line pointing to the other views" do
    assert ResultsAnswer.no_niches_note(answer(%{band: :no_niches, niches: 0})) ==
             "Nothing is left to choose from. Every search I found, and why I left some out, is in the other views."
  end

  test "an answer with searches says what they can't tell, with the guide to testing an idea" do
    for band <- [:some, :many] do
      assert [%{id: :limits, text: text, link: link}] = ResultsAnswer.notes(answer(%{band: band}), country_run())
      assert text =~ "What this can't tell you"
      assert text =~ "recommendations, social media or marketplaces"
      assert link == %{label: "How to test a business idea", path: "/guides/how-to-test-a-business-idea"}
      assert DirmoonWeb.GuideHTML.guide(Path.basename(link.path))
    end
  end

  test "an answer with almost no searches says that doesn't prove the idea bad and names other ways to test it" do
    assert [%{id: :other_ways, text: text, link: %{path: "/guides/how-to-test-a-business-idea"}}] =
             ResultsAnswer.notes(answer(%{band: :none, demand: 0}), country_run())

    assert text =~ "Few searches don't prove the idea is bad."
    assert text =~ "social media"
    assert text =~ "marketplace"
    assert text =~ "talk to people who have the problem"
  end

  test "a city run judged on its country says Google has no figures for the city, a run judged on its city doesn't" do
    assert [%{id: :city_without_figures, text: text}, %{id: :limits}] =
             ResultsAnswer.notes(answer(%{place: :country}), run())

    assert text ==
             "Google has no figures for Płock, so these are the searches in Poland. Only some of them come from Płock."

    assert [%{id: :limits}] = ResultsAnswer.notes(answer(%{place: :city}), run())
  end

  test "an answer whose checked searches show Google's map says for how many and what being on it takes" do
    assert [%{id: :map, text: text}, %{id: :limits}] =
             ResultsAnswer.notes(answer(%{map: %{checked: 5, with_map: 3}}), country_run())

    assert text =~ "For 3 of the 5 searches I checked, Google also shows a map of local businesses."
    assert text =~ "Google Business Profile"
    assert ResultsAnswer.map_scope(4, 4) == "For every search I checked"
    assert ResultsAnswer.map_scope(1, 1) == "For the search I checked"
    assert ResultsAnswer.map_scope(2, 1) == "For 1 of the 2 searches I checked"
  end

  test "an answer with no Niche on offer adds nothing" do
    assert ResultsAnswer.notes(answer(%{band: :no_niches, map: %{checked: 2, with_map: 2}}), run()) == []
  end

  test "a run with a Niche on offer gets no line about the other views" do
    assert ResultsAnswer.no_niches_note(answer(%{band: :some})) == nil
  end

  test "the three facts give the Demand, the top search's ad click price and the weak first pages" do
    answer =
      answer(%{
        demand: 2_150,
        phrases: 23,
        niches: 4,
        checked: 3,
        weak: 2,
        top_phrase: %{
          phrase: "czarter jachtu testowy",
          volume: 480,
          cpc: ClickValue.cut_offs().little_from,
          currency: "USD"
        }
      })

    assert ResultsAnswer.facts(answer, run()) == [
             %{
               id: :demand,
               question: "Does anyone search for it?",
               value: "Yes, but not many: 2,150 times a month",
               note:
                 "in Poland · Added up from 23 different searches about your idea. Near-identical searches are counted once."
             },
             %{
               id: :value,
               question: "Is a visitor worth money?",
               value: "A little: businesses pay #{Format.money(ClickValue.cut_offs().little_from, "USD")} for one click",
               note:
                 "What businesses pay Google for one visitor from “czarter jachtu testowy”, the most typed search. " <>
                   "The more they pay, the more a customer is worth to them."
             },
             %{
               id: :first_page,
               question: "Can you get onto Google's first page, the first 10 results it shows?",
               value: "Yes, for 2 of the 3",
               note:
                 "I count it as easy when Google's first page for it is mostly guides, blogs, forums and business directories, " <>
                   "which a business's page usually beats. A new site still needs months to get there."
             }
           ]
  end

  test "the first-page fact's note names the rule it counts when the one checked topic's first page isn't weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 1, weak: 0}), run())

    assert first_page.value == "Not easily: the one I checked is hard"

    assert first_page.note ==
             "I count it as easy when Google's first page for it is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats. A new site still needs months to get there."
  end

  test "the first-page fact's note names the rule it counts when no checked topic's first page is weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 3, weak: 0}), run())

    assert first_page.value == "Not easily: none of the 3 is easy"

    assert first_page.note ==
             "I count it as easy when Google's first page for it is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats. A new site still needs months to get there."
  end

  test "the facts take the singular for one search, one topic and one time a month" do
    [demand, _value, first_page] =
      ResultsAnswer.facts(answer(%{demand: 1, phrases: 1, niches: 1, checked: 1, weak: 0}), run())

    assert demand.value == "Yes, but not many: 1 time a month"

    assert demand.note ==
             "in Poland · Added up from 1 search about your idea. Near-identical searches are counted once."

    assert first_page.value == "Not easily: the one I checked is hard"
  end

  test "the first-page fact says when the one checked topic's first page is weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 1, weak: 1}), run())

    assert first_page.value == "Yes, for the one I checked"

    assert first_page.note ==
             "I count it as easy when Google's first page for it is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats. A new site still needs months to get there."
  end

  test "the ad click price is in the top search's own currency" do
    top_phrase = %{phrase: "czarter testowy", volume: 90, cpc: Decimal.new("2.5"), currency: "EUR"}
    [_demand, value, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: top_phrase}), run())

    assert value.value == "Businesses pay 2.50 EUR for one click"
  end

  test "the value fact names the top search nobody pays for ads on when it has no ad click price" do
    top_phrase = %{phrase: "czarter testowy", volume: 90, cpc: nil, currency: nil}
    [_demand, value, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: top_phrase}), run())

    assert %{
             value: "No sign of it: nobody pays Google for ads on this",
             note:
               "Businesses don't pay Google for ads on “czarter testowy”, the most typed search, " <>
                 "so a visitor from it isn't worth money to them yet."
           } = value
  end

  test "the value fact says no kept search is typed often enough to measure when there is no top search" do
    [_demand, value, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: nil}), run())

    assert %{
             value: "No searches",
             note: "No measured search to price."
           } = value
  end

  test "the first-page fact says when no topic's first page was checked" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 0, weak: 0}), run())

    assert %{value: "I didn't check", note: "I didn't check Google's first page for any of them."} = first_page
  end

  test "the demand fact names the city a run is judged on" do
    [demand, _value, _first_page] = ResultsAnswer.facts(answer(%{place: :city, demand: 2_150}), run())

    assert demand.value == "Yes, but not many: 2,150 times a month"
    assert demand.note =~ ~r/^in Płock · /
  end

  test "the demand fact puts the before a country that English names with it" do
    answer = answer(%{place: :country})

    assert [%{note: "in the United States · " <> _} | _] =
             ResultsAnswer.facts(answer, %Run{country_name: "United States"})

    assert [%{note: "in the Netherlands · " <> _} | _] = ResultsAnswer.facts(answer, %Run{country_name: "Netherlands"})
    assert [%{note: "in Poland · " <> _} | _] = ResultsAnswer.facts(answer, %Run{country_name: "Poland"})
  end

  test "the demand fact of a whole-world run says worldwide" do
    [demand, _value, _first_page] = ResultsAnswer.facts(answer(%{place: :world}), %Run{country_name: nil})

    assert demand.note =~ ~r/^worldwide · /
  end

  test "the demand fact says Google can't measure a search, and where, when the Demand is zero" do
    [demand, _value, _first_page] =
      ResultsAnswer.facts(answer(%{band: :none, place: :country, demand: 0}), %Run{country_name: "United States"})

    assert demand == %{
             id: :demand,
             question: "Does anyone search for it?",
             value: "Almost none: too few for Google to measure",
             note:
               "in the United States · Google's figures show no searches a month about your idea. They are rounded, so a few may still happen."
           }
  end

  test "the value fact answers in words by the band of the click price, the price as the evidence" do
    %{little_from: little_from, worth_from: worth_from} = ClickValue.cut_offs()
    hardly = Decimal.sub(little_from, Decimal.new("0.01"))

    for {cpc, value} <- [
          {worth_from, "Yes: businesses pay #{Format.money(worth_from, "USD")} for one click"},
          {little_from, "A little: businesses pay #{Format.money(little_from, "USD")} for one click"},
          {hardly, "Hardly: businesses pay only #{Format.money(hardly, "USD")} for one click"}
        ] do
      top_phrase = %{phrase: "fraza testowa", volume: 200, cpc: cpc, currency: "USD"}
      [_demand, fact, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: top_phrase}), run())

      assert fact.value == value
    end
  end

  test "the demand fact answers in the headline's words: many, not many or almost nobody" do
    for {band, answer_words} <- [many: "Yes: ", some: "Yes, but not many: ", none: "Very few: "] do
      [demand, _value, _first_page] = ResultsAnswer.facts(answer(%{band: band, demand: 437}), run())

      assert demand.value == "#{answer_words}437 times a month"
    end
  end

  test "the first-page fact says yes for all when every checked one is easy" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 3, weak: 3}), run())

    assert first_page.value == "Yes, for all 3"
  end

  defp run, do: %Run{city: "Płock", country_name: "Poland"}

  defp country_run, do: %Run{country_name: "Poland"}

  defp answer(attrs) do
    Map.merge(
      %{
        band: :some,
        demand: 437,
        place: :country,
        niches: 3,
        phrases: 12,
        checked: 2,
        weak: 1,
        top_phrase: %{phrase: "fraza testowa", volume: 200, cpc: Decimal.new("0.5"), currency: "USD"},
        map: %{checked: 0, with_map: 0}
      },
      attrs
    )
  end
end
