defmodule DirmoonWeb.Results.FiguresTest do
  use ExUnit.Case, async: true

  alias DirmoonWeb.Results.Figures

  test "a known whole number is written with thousands separated" do
    assert Figures.integer_or_missing(12_400) == "12,400"
  end

  test "a known Current Position is written with one decimal place" do
    assert Figures.position_or_missing(Decimal.new("3.40")) == "3.4"
  end

  test "a missing figure is shown as a dash" do
    assert Figures.integer_or_missing(nil) == Figures.missing()
    assert Figures.position_or_missing(nil) == Figures.missing()
    assert Figures.missing() == "—"
  end
end
