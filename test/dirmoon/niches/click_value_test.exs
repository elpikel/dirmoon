defmodule Dirmoon.Niches.ClickValueTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Niches.ClickValue

  @cent Decimal.new("0.01")

  test "a click price from the upper cut-off says yes, a visitor is worth money" do
    %{worth_from: worth_from} = cut_offs = ClickValue.cut_offs()

    assert ClickValue.band(worth_from, "USD", cut_offs) == :yes
    assert ClickValue.band(Decimal.mult(worth_from, 3), "USD", cut_offs) == :yes
  end

  test "a click price from the lower cut-off up to just under the upper one says a little" do
    %{little_from: little_from, worth_from: worth_from} = cut_offs = ClickValue.cut_offs()

    assert ClickValue.band(little_from, "USD", cut_offs) == :a_little
    assert ClickValue.band(Decimal.sub(worth_from, @cent), "USD", cut_offs) == :a_little
  end

  test "a click price under the lower cut-off says hardly" do
    %{little_from: little_from} = cut_offs = ClickValue.cut_offs()

    assert ClickValue.band(Decimal.sub(little_from, @cent), "USD", cut_offs) == :hardly
    assert ClickValue.band(Decimal.new(0), "USD", cut_offs) == :hardly
  end

  test "no click price means nobody pays for ads on it" do
    assert ClickValue.band(nil, "USD") == :no_ads
    assert ClickValue.band(nil, nil) == :no_ads
  end

  test "a price in another currency is not judged against the USD cut-offs" do
    assert ClickValue.band(ClickValue.cut_offs().worth_from, "EUR") == :unknown
  end

  test "the cut-offs come from config, the lower below the upper" do
    %{little_from: little_from, worth_from: worth_from} = ClickValue.cut_offs()

    assert Decimal.lt?(little_from, worth_from)
  end
end
