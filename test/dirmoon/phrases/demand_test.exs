defmodule Dirmoon.Phrases.DemandTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Phrases.Demand

  test "near-identical Phrases add their Volume once to the Demand" do
    trend = [%{"year" => 2026, "month" => 10, "search_volume" => 40}]
    near_identical = %{volume: 40, cpc: Decimal.new("1.20"), trend: trend}
    different = %{volume: 15, cpc: Decimal.new("1.20"), trend: trend}

    assert Demand.total([near_identical, near_identical, different]) == 55
  end

  test "Phrases that differ only in their Trend each add their Volume" do
    first = %{volume: 40, cpc: nil, trend: [%{"year" => 2026, "month" => 10, "search_volume" => 40}]}
    second = %{volume: 40, cpc: nil, trend: [%{"year" => 2026, "month" => 10, "search_volume" => 45}]}

    assert Demand.total([first, second]) == 80
  end

  test "Phrases whose CPC differs only in written precision count once" do
    first = %{volume: 25, cpc: Decimal.new("1.50"), trend: []}
    second = %{volume: 25, cpc: Decimal.new("1.5"), trend: []}

    assert Demand.total([first, second]) == 25
  end

  test "a Phrase without a Volume adds nothing to the Demand" do
    assert Demand.total([%{volume: nil, cpc: nil, trend: nil}, %{volume: 30, cpc: nil, trend: []}]) == 30
  end

  test "no Phrases make no Demand" do
    assert Demand.total([]) == 0
  end

  test "a Niche's trend sums each month over its Phrases, oldest month first" do
    first = %{volume: 30, cpc: nil, trend: [month(2026, 10, 20), month(2026, 9, 10)]}
    second = %{volume: 12, cpc: nil, trend: [month(2026, 10, 7), month(2026, 9, 3)]}

    assert Demand.trend([first, second]) == [
             %{year: 2026, month: 9, volume: 13},
             %{year: 2026, month: 10, volume: 27}
           ]
  end

  test "a Niche's trend keeps only the months every Phrase with a Trend covers" do
    fetched_in_november = %{volume: 30, cpc: nil, trend: [month(2026, 10, 20), month(2026, 9, 10)]}
    fetched_in_december = %{volume: 12, cpc: nil, trend: [month(2026, 11, 8), month(2026, 10, 7)]}
    without_trend = %{volume: 5, cpc: nil, trend: []}

    assert Demand.trend([fetched_in_november, fetched_in_december, without_trend]) == [
             %{year: 2026, month: 10, volume: 27}
           ]
  end

  test "a Niche's trend keeps at most the latest twelve months" do
    months = for offset <- 0..12, do: month(2025 + div(offset + 9, 12), rem(offset + 9, 12) + 1, offset)

    trend = Demand.trend([%{volume: 12, cpc: nil, trend: months}])

    assert Enum.count(trend) == 12
    assert List.first(trend) == %{year: 2025, month: 11, volume: 1}
    assert List.last(trend) == %{year: 2026, month: 10, volume: 12}
  end

  test "near-identical Phrases add their months once to the trend" do
    trend = [month(2026, 10, 40)]
    near_identical = %{volume: 40, cpc: Decimal.new("1.20"), trend: trend}
    different = %{volume: 15, cpc: Decimal.new("1.20"), trend: [month(2026, 10, 15)]}

    assert Demand.trend([near_identical, near_identical, different]) == [%{year: 2026, month: 10, volume: 55}]
  end

  test "a month without a figure adds nothing to the trend but keeps its place" do
    first = %{volume: 8, cpc: nil, trend: [month(2026, 10, nil), month(2026, 9, nil)]}
    second = %{volume: 9, cpc: nil, trend: [month(2026, 10, 9), month(2026, 9, nil)]}

    assert Demand.trend([first, second]) == [
             %{year: 2026, month: 9, volume: 0},
             %{year: 2026, month: 10, volume: 9}
           ]
  end

  test "Phrases without monthly figures make no trend" do
    assert Demand.trend([%{volume: nil, cpc: nil, trend: nil}, %{volume: 5, cpc: nil, trend: []}]) == []
  end

  defp month(year, month, search_volume), do: %{"year" => year, "month" => month, "search_volume" => search_volume}
end
