defmodule DirmoonWeb.ResultsAnswerTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Research.Run
  alias DirmoonWeb.ResultsAnswer

  test "a run whose Demand is below the skip cut-off is answered with almost nobody searches" do
    assert ResultsAnswer.headline(answer(%{band: :none})) == "Almost nobody searches for this."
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
             rest: "Almost nobody searches for this."
           }

    assert ResultsAnswer.headline_parts(answer(%{band: :no_niches})) == %{good_news: nil, rest: "No topic left."}
  end

  test "a run with no Niche on offer is answered with no topic left" do
    assert ResultsAnswer.headline(answer(%{band: :no_niches})) == "No topic left."
  end

  test "a run without a Niche on offer gets the line pointing to the other views" do
    assert ResultsAnswer.no_niches_note(answer(%{band: :no_niches, niches: 0})) ==
             "There is no topic left. Every search I found, and why I left some out, is in the other views."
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
        top_phrase: %{phrase: "czarter jachtu testowy", volume: 480, cpc: Decimal.new("1.3"), currency: "USD"}
      })

    assert ResultsAnswer.facts(answer, run()) == [
             %{
               id: :demand,
               question: "Does anyone search for it?",
               value: "2,150 times a month",
               note: "in Poland · 23 different searches in 4 topics. Near-identical searches are counted once."
             },
             %{
               id: :value,
               question: "Is a visitor worth money?",
               value: "$1.30 a click",
               note: "Ad click price of “czarter jachtu testowy”, the most typed search."
             },
             %{
               id: :first_page,
               question: "Can you get onto Google's first page?",
               value: "On 2 of 3 topics",
               note:
                 "Topics whose first page is mostly guides, blogs, forums and business directories, " <>
                   "which a business's page usually beats."
             }
           ]
  end

  test "the first-page fact's note names the rule it counts when the one checked topic's first page isn't weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 1, weak: 0}), run())

    assert first_page.value == "Not on the one topic I checked"

    assert first_page.note ==
             "Topics whose first page is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats."
  end

  test "the first-page fact's note names the rule it counts when no checked topic's first page is weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 3, weak: 0}), run())

    assert first_page.value == "On 0 of 3 topics"

    assert first_page.note ==
             "Topics whose first page is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats."
  end

  test "the facts take the singular for one search, one topic and one time a month" do
    [demand, _value, first_page] =
      ResultsAnswer.facts(answer(%{demand: 1, phrases: 1, niches: 1, checked: 1, weak: 0}), run())

    assert demand.value == "1 time a month"
    assert demand.note == "in Poland · 1 different search in 1 topic. Near-identical searches are counted once."
    assert first_page.value == "Not on the one topic I checked"
  end

  test "the first-page fact says when the one checked topic's first page is weak" do
    [_demand, _value, first_page] = ResultsAnswer.facts(answer(%{checked: 1, weak: 1}), run())

    assert first_page.value == "On the one topic I checked"

    assert first_page.note ==
             "Topics whose first page is mostly guides, blogs, forums and business directories, " <>
               "which a business's page usually beats."
  end

  test "the ad click price is in the top search's own currency" do
    top_phrase = %{phrase: "czarter testowy", volume: 90, cpc: Decimal.new("2.5"), currency: "EUR"}
    [_demand, value, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: top_phrase}), run())

    assert value.value == "2.50 EUR a click"
  end

  test "the value fact names the top search nobody pays for ads on when it has no ad click price" do
    top_phrase = %{phrase: "czarter testowy", volume: 90, cpc: nil, currency: nil}
    [_demand, value, _first_page] = ResultsAnswer.facts(answer(%{top_phrase: top_phrase}), run())

    assert %{value: "No ads", note: "Nobody pays Google for ads on “czarter testowy”, the most typed search."} = value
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

    assert %{value: "Not checked", note: "I didn't check Google's first page for any topic."} = first_page
  end

  test "the demand fact names the city a run is judged on" do
    [demand, _value, _first_page] = ResultsAnswer.facts(answer(%{place: :city, demand: 2_150}), run())

    assert demand.value == "2,150 times a month"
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
             value: "Too few to measure",
             note: "in the United States · Google can't measure even one search a month about your idea."
           }
  end

  defp run, do: %Run{city: "Płock", country_name: "Poland"}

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
        top_phrase: %{phrase: "fraza testowa", volume: 200, cpc: Decimal.new("0.5"), currency: "USD"}
      },
      attrs
    )
  end
end
