defmodule DirmoonWeb.Results.FiguresTest do
  use ExUnit.Case, async: true

  alias DirmoonWeb.Results.Figures

  test "known figures are written as numbers" do
    assert Figures.volume(12_400) == "12,400"
    assert Figures.click_price(Decimal.new("1.3"), "USD") == "$1.30"
    assert Figures.position(Decimal.new("3.40")) == "3.4"
  end

  test "a missing figure says in words what is missing, never a dash" do
    assert Figures.volume(nil) == "too few to measure"
    assert Figures.click_price(nil, "USD") == "no ads"
    assert Figures.position(nil) == "not found"
  end
end
