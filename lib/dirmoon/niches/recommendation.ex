defmodule Dirmoon.Niches.Recommendation do
  @moduledoc """
  What dirmoon says to do about a Niche, worked out when shown and never
  stored: `:go` (Demand at or above the skip cut-off and a weak Competition
  Verdict), `:harder` (the same Demand with a medium or strong verdict, or a
  first page that wasn't checked) or `:skip` (Demand below the cut-off).
  Pure: the caller passes the cut-off of the place the run is judged on.
  """

  alias Dirmoon.Niches.Niche

  @recommendations [:go, :harder, :skip]
  @start_here_recommendations [:go, :harder]
  @rank_by_recommendation @recommendations |> Enum.with_index() |> Map.new()

  @doc """
  The Recommendation for a Niche's `demand` and pooled `verdict`
  (`:weak | :medium | :strong`, nil when its first page wasn't checked).
  """
  def for(%{demand: demand}, skip_below) when demand < skip_below, do: :skip
  def for(%{verdict: :weak}, _skip_below), do: :go
  def for(%{verdict: _medium_strong_or_unchecked}, _skip_below), do: :harder

  @doc """
  Niche summaries (`%{niche: %Niche{}, recommendation:, demand:, beatable_share:}`)
  in rank order: Go, then Harder, then Skip; inside a group the highest
  Demand × beatable share first, Niches whose first page wasn't checked
  after the checked ones, ties in the model's order (`position`).
  """
  def rank(summaries) when is_list(summaries) do
    Enum.sort_by(summaries, &rank_key/1)
  end

  @doc """
  The Niche to start with, from summaries in rank order: the first Go Niche
  still on offer (`Niche.choosable?/1`), else the first Harder one, else nil.
  """
  def start_here(ranked_summaries) when is_list(ranked_summaries) do
    Enum.find_value(@start_here_recommendations, fn recommendation ->
      Enum.find(ranked_summaries, &(&1.recommendation == recommendation and Niche.choosable?(&1.niche)))
    end)
  end

  defp rank_key(%{recommendation: recommendation, niche: %Niche{position: position}} = summary) do
    {Map.fetch!(@rank_by_recommendation, recommendation), beatable_rank(summary), position}
  end

  defp beatable_rank(%{beatable_share: nil}), do: {1, 0}
  defp beatable_rank(%{beatable_share: beatable_share, demand: demand}), do: {0, -(demand * beatable_share)}
end
