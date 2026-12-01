defmodule Dirmoon.Phrases.Demand do
  @moduledoc """
  A Niche's Demand, and its monthly searches, from the Metrics of its kept
  Phrases in the place the run is judged on. Phrases with the same Volume, CPC and Trend are counted once,
  because the keyword API reports one figure for near-identical searches.
  Pure: takes rows, touches no database.
  """

  @trend_months 12

  @doc """
  The summed Volume of `rows` (`%{volume:, cpc:, trend:}`), near-identical
  rows counted once and a missing Volume counted as 0.
  """
  def total(rows) when is_list(rows) do
    rows
    |> Enum.uniq_by(&figures_key/1)
    |> Enum.map(&(&1.volume || 0))
    |> Enum.sum()
  end

  @doc """
  The monthly searches of `rows` (`%{volume:, cpc:, trend:}`, each Trend a
  list of `%{"year", "month", "search_volume"}` maps), summed month by month
  with near-identical rows counted once, oldest month first. Only the months
  every counted row with a Trend covers are kept, at most the latest
  #{@trend_months}, since Metrics fetched in different months cover different
  windows. A month without a figure adds 0; rows without a Trend add no month
  and narrow none.

  Returns `[%{year: integer, month: integer, volume: integer}]`.
  """
  def trend(rows) when is_list(rows) do
    rows
    |> Enum.uniq_by(&figures_key/1)
    |> Enum.map(&(&1.trend || []))
    |> Enum.reject(&(&1 == []))
    |> summed_shared_months()
    |> Enum.take(-@trend_months)
  end

  @doc """
  What makes two rows (`%{volume:, cpc:, trend:}`) near-identical: the
  same Volume, CPC (however many trailing zeros) and Trend. `total/1` and
  `trend/1` count rows with the same key once; Step 4 leaves out Google's
  close variants of one search by it (`Dirmoon.Niches.Grouping`).
  """
  def figures_key(%{volume: volume, cpc: cpc, trend: trend}) do
    %{volume: volume, cpc: comparable_cpc(cpc), trend: trend}
  end

  defp summed_shared_months([]), do: []

  defp summed_shared_months(trends) do
    shared_months =
      trends
      |> Enum.map(&MapSet.new(&1, fn trend_month -> month_key(trend_month) end))
      |> Enum.reduce(&MapSet.intersection/2)

    trends
    |> List.flatten()
    |> Enum.filter(&MapSet.member?(shared_months, month_key(&1)))
    |> Enum.group_by(&month_key/1, &(&1["search_volume"] || 0))
    |> Enum.sort()
    |> Enum.map(fn {{year, month}, volumes} -> %{year: year, month: month, volume: Enum.sum(volumes)} end)
  end

  defp month_key(trend_month), do: {trend_month["year"], trend_month["month"]}

  defp comparable_cpc(nil), do: nil
  defp comparable_cpc(%Decimal{} = cpc), do: Decimal.normalize(cpc)
end
