defmodule Dirmoon.Niches.AnswerTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Niches
  alias Dirmoon.Niches.Answer
  alias Dirmoon.Niches.Niche

  test "Niches whose Demand sums to less than the skip cut-off make almost nobody search" do
    summaries = [summary(%{demand: skip_below() - 2}), summary(%{demand: 1})]

    assert %{band: :none, demand: demand, niches: 2} = Answer.build(summaries, run_facts())
    assert demand == skip_below() - 1
  end

  test "Niches whose Demand sums to the skip cut-off make some search" do
    summaries = [summary(%{demand: skip_below() - 1}), summary(%{demand: 1})]

    assert %{band: :some} = Answer.build(summaries, run_facts())
  end

  test "Niches whose Demand sums to just under the many cut-off still make some search" do
    assert %{band: :some} = Answer.build([summary(%{demand: many_from() - 1})], run_facts())
  end

  test "Niches whose Demand sums to the many cut-off make many search" do
    summaries = [summary(%{demand: many_from() - skip_below()}), summary(%{demand: skip_below()})]

    assert %{band: :many, demand: demand} = Answer.build(summaries, run_facts())
    assert demand == many_from()
  end

  test "a run judged on its city is banded with the cut-offs it is given" do
    city_facts = run_facts(%{place: :city, skip_below: city_skip_below(), many_from: city_many_from()})

    assert %{band: :many, place: :city} = Answer.build([summary(%{demand: city_many_from()})], city_facts)
  end

  test "the Answer carries the cut-offs it was banded with" do
    city_facts = run_facts(%{place: :city, skip_below: city_skip_below(), many_from: city_many_from()})

    assert %{skip_below: skip_below, many_from: many_from} = Answer.build([summary(%{demand: 0})], city_facts)
    assert {skip_below, many_from} == {city_skip_below(), city_many_from()}
  end

  test "rejected Niches add neither to the Demand nor to the Niches on offer" do
    summaries = [
      summary(%{demand: skip_below()}),
      summary(%{demand: many_from(), status: :rejected}),
      summary(%{demand: 0, status: :chosen})
    ]

    assert %{band: :some, demand: demand, niches: 2} = Answer.build(summaries, run_facts())
    assert demand == skip_below()
  end

  test "the Answer counts the Niches whose first page was checked and those found weak" do
    summaries = [
      summary(%{demand: skip_below(), verdict: :weak}),
      summary(%{demand: skip_below(), verdict: :medium}),
      summary(%{demand: skip_below(), verdict: :strong}),
      summary(%{demand: skip_below(), verdict: nil}),
      summary(%{demand: skip_below(), verdict: :weak, status: :rejected})
    ]

    assert %{niches: 4, checked: 3, weak: 1} = Answer.build(summaries, run_facts())
  end

  test "the Answer carries the place, the kept Phrase count and the most typed Phrase it is given" do
    top_phrase = %{phrase: "fraza testowa odpowiedzi", volume: skip_below(), cpc: Decimal.new("0.70"), currency: "PLN"}

    map = %{checked: 5, with_map: 3}

    assert %{place: :country, phrases: 7, top_phrase: ^top_phrase, map: ^map} =
             Answer.build(
               [summary(%{demand: skip_below()})],
               run_facts(%{phrases: 7, top_phrase: top_phrase, map: map})
             )
  end

  test "a run whose every Niche was rejected has no Niche to choose" do
    summaries = [summary(%{demand: many_from(), status: :rejected})]

    assert %{band: :no_niches, demand: 0, niches: 0, checked: 0, weak: 0} = Answer.build(summaries, run_facts())
  end

  test "a run without Niches has no Niche to choose" do
    assert %{band: :no_niches, demand: 0, niches: 0, top_phrase: nil} = Answer.build([], run_facts())
  end

  defp summary(%{demand: demand} = attributes) do
    verdict = Map.get(attributes, :verdict)

    %{
      niche: %Niche{status: Map.get(attributes, :status, :proposed)},
      demand: demand,
      competition: verdict && %{verdict: verdict, holders: "guides and blogs"}
    }
  end

  defp run_facts(overrides \\ %{}) do
    Map.merge(
      %{
        place: :country,
        skip_below: skip_below(),
        many_from: many_from(),
        phrases: 0,
        top_phrase: nil,
        map: %{checked: 0, with_map: 0}
      },
      overrides
    )
  end

  defp skip_below, do: cut_off(:skip_below)

  defp many_from, do: cut_off(:many_from)

  defp city_skip_below, do: cut_off(:city_skip_below)

  defp city_many_from, do: cut_off(:city_many_from)

  defp cut_off(key), do: :dirmoon |> Application.fetch_env!(Niches) |> Keyword.fetch!(key)
end
