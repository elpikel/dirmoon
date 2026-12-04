defmodule Dirmoon.Niches.Answer do
  @moduledoc """
  What the results say about the whole business idea, worked out from the
  Demand of the Niches still on offer and never stored: almost nobody
  searches for it (`:none`), people search for it but not many (`:some`),
  people search for it (`:many`), or there is no Niche left to choose
  (`:no_niches`). Pure: the caller passes the cut-offs of the place the run
  is judged on.
  """

  alias Dirmoon.Niches.Niche

  @doc """
  The Answer from Niche summaries (`%{niche: %Niche{}, demand:, competition:}`,
  rejected ones included and left out here) and the run's facts:
  `place`, its `skip_below` and `many_from` cut-offs, the number of kept
  Phrases in the Niches on offer (`phrases`) and the most typed of them
  (`top_phrase`, with its Volume, CPC and currency) and for how many
  checked Phrases Google shows a map of local businesses (`map`), passed
  through with the two cut-offs.
  `demand` sums the Niches on offer, `niches` counts them, `checked` those
  whose first page was checked and `weak` those of them with a weak
  Competition Verdict.

  Returns `%{band: :none | :some | :many | :no_niches, demand:, place:, skip_below:, many_from:, niches:, checked:, weak:, phrases:, top_phrase:, map:}`.
  """
  def build(summaries, %{place: place, skip_below: skip_below, many_from: many_from} = run_facts)
      when is_list(summaries) do
    on_offer = Enum.filter(summaries, &Niche.choosable?(&1.niche))
    demand = on_offer |> Enum.map(& &1.demand) |> Enum.sum()
    checked = Enum.reject(on_offer, &is_nil(&1.competition))

    %{
      band: band(%{niches: length(on_offer), demand: demand}, %{skip_below: skip_below, many_from: many_from}),
      demand: demand,
      place: place,
      skip_below: skip_below,
      many_from: many_from,
      niches: length(on_offer),
      checked: length(checked),
      weak: Enum.count(checked, &(&1.competition.verdict == :weak)),
      phrases: run_facts.phrases,
      top_phrase: run_facts.top_phrase,
      map: run_facts.map
    }
  end

  defp band(%{niches: 0}, _cut_offs), do: :no_niches
  defp band(%{demand: demand}, %{skip_below: skip_below}) when demand < skip_below, do: :none
  defp band(%{demand: demand}, %{many_from: many_from}) when demand < many_from, do: :some
  defp band(_on_offer, _cut_offs), do: :many
end
