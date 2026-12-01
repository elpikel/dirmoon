defmodule Dirmoon.Niches.RecommendationTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Niches.Niche
  alias Dirmoon.Niches.Recommendation

  @skip_below 50

  test "a Niche with Demand at the cut-off and weak competition is Go" do
    assert Recommendation.for(%{demand: @skip_below, verdict: :weak}, @skip_below) == :go
  end

  test "a Niche with Demand above the cut-off and medium competition is Harder" do
    assert Recommendation.for(%{demand: @skip_below + 1, verdict: :medium}, @skip_below) == :harder
  end

  test "a Niche with Demand above the cut-off and strong competition is Harder" do
    assert Recommendation.for(%{demand: @skip_below + 1, verdict: :strong}, @skip_below) == :harder
  end

  test "a Niche with Demand above the cut-off whose first page wasn't checked is Harder" do
    assert Recommendation.for(%{demand: @skip_below + 1, verdict: nil}, @skip_below) == :harder
  end

  test "a Niche with Demand below the cut-off is Skip whatever its competition" do
    recommendations =
      Enum.map([:weak, :medium, :strong, nil], &Recommendation.for(%{demand: @skip_below - 1, verdict: &1}, @skip_below))

    assert recommendations == [:skip, :skip, :skip, :skip]
  end

  test "ranking puts Go Niches first, then Harder, then Skip" do
    skip = summary(%{position: 1, recommendation: :skip, demand: 900, beatable_share: 1.0})
    harder = summary(%{position: 2, recommendation: :harder, demand: 900, beatable_share: 1.0})
    go = summary(%{position: 3, recommendation: :go, demand: 60, beatable_share: 0.6})

    assert Recommendation.rank([skip, harder, go]) == [go, harder, skip]
  end

  test "inside a group the higher Demand times beatable share comes first" do
    more_searched = summary(%{position: 1, recommendation: :go, demand: 300, beatable_share: 0.6})
    easier_to_beat = summary(%{position: 2, recommendation: :go, demand: 200, beatable_share: 1.0})

    assert Recommendation.rank([more_searched, easier_to_beat]) == [easier_to_beat, more_searched]
  end

  test "inside a group a tie goes to the Niche the model listed first" do
    later = summary(%{position: 2, recommendation: :go, demand: 100, beatable_share: 0.6})
    earlier = summary(%{position: 1, recommendation: :go, demand: 200, beatable_share: 0.3})

    assert Recommendation.rank([later, earlier]) == [earlier, later]
  end

  test "inside a group an unchecked Niche comes after the checked ones" do
    unchecked = summary(%{position: 1, recommendation: :harder, demand: 5_000, beatable_share: nil})
    nothing_beatable = summary(%{position: 2, recommendation: :harder, demand: 60, beatable_share: 0.0})

    assert Recommendation.rank([unchecked, nothing_beatable]) == [nothing_beatable, unchecked]
  end

  test "unchecked Niches of one group keep the model's order" do
    second = summary(%{position: 2, recommendation: :harder, demand: 5_000, beatable_share: nil})
    first = summary(%{position: 1, recommendation: :harder, demand: 60, beatable_share: nil})

    assert Recommendation.rank([second, first]) == [first, second]
  end

  test "Start Here is the first Go Niche still on offer" do
    rejected_go = summary(%{position: 1, recommendation: :go, status: :rejected})
    chosen_go = summary(%{position: 2, recommendation: :go, status: :chosen})
    proposed_go = summary(%{position: 3, recommendation: :go})

    assert Recommendation.start_here([rejected_go, chosen_go, proposed_go]) == chosen_go
  end

  test "Start Here is the first Harder Niche still on offer when there is no Go one" do
    rejected_go = summary(%{position: 1, recommendation: :go, status: :rejected})
    rejected_harder = summary(%{position: 2, recommendation: :harder, status: :rejected})
    harder = summary(%{position: 3, recommendation: :harder})
    skip = summary(%{position: 4, recommendation: :skip})

    assert Recommendation.start_here([rejected_go, rejected_harder, harder, skip]) == harder
  end

  test "there is no Start Here when no Go or Harder Niche is on offer" do
    rejected_harder = summary(%{position: 1, recommendation: :harder, status: :rejected})
    skip = summary(%{position: 2, recommendation: :skip})

    assert Recommendation.start_here([rejected_harder, skip]) == nil
  end

  defp summary(attributes) do
    %{
      niche: %Niche{position: attributes.position, status: Map.get(attributes, :status, :proposed)},
      recommendation: attributes.recommendation,
      demand: Map.get(attributes, :demand, 0),
      beatable_share: Map.get(attributes, :beatable_share)
    }
  end
end
