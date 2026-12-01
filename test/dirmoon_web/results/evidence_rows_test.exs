defmodule DirmoonWeb.Results.EvidenceRowsTest do
  use ExUnit.Case, async: true

  alias Dirmoon.PriceChecks.PriceCheck
  alias DirmoonWeb.Results.EvidenceRows

  test "every part starts closed" do
    rows = EvidenceRows.new()

    for part <- [:phrases, :first_pages, :prices, {:first_page, 7}] do
      refute EvidenceRows.open?(rows, part)
    end
  end

  test "each part's param reads back as that part" do
    for part <- [:phrases, :first_pages, :prices, {:first_page, 42}] do
      assert part |> EvidenceRows.param() |> EvidenceRows.parse() == {:ok, part}
    end
  end

  test "an unknown or malformed row param is refused" do
    for param <- ["", "searches", "first-page-", "first-page-7a", "first-page-x", nil] do
      assert EvidenceRows.parse(param) == :error
    end
  end

  test "toggling opens a closed part and closes it again" do
    opened = EvidenceRows.toggle(EvidenceRows.new(), :phrases)

    assert EvidenceRows.open?(opened, :phrases)
    refute opened |> EvidenceRows.toggle(:phrases) |> EvidenceRows.open?(:phrases)
  end

  test "opening a first page opens the row holding it too" do
    rows = EvidenceRows.open_first_page(EvidenceRows.new(), 9)

    assert EvidenceRows.open?(rows, :first_pages)
    assert EvidenceRows.open?(rows, {:first_page, 9})
    refute EvidenceRows.open?(rows, {:first_page, 10})
  end

  test "a checking or failed Price Check opens the prices row" do
    for status <- [:checking, :failed] do
      assert EvidenceRows.new()
             |> EvidenceRows.follow_price_check(%PriceCheck{status: status})
             |> EvidenceRows.open?(:prices)
    end
  end

  test "a finished Price Check or none leaves the prices row as it is" do
    refute EvidenceRows.new()
           |> EvidenceRows.follow_price_check(%PriceCheck{status: :done})
           |> EvidenceRows.open?(:prices)

    refute EvidenceRows.new() |> EvidenceRows.follow_price_check(nil) |> EvidenceRows.open?(:prices)

    opened = EvidenceRows.toggle(EvidenceRows.new(), :prices)
    assert opened |> EvidenceRows.follow_price_check(%PriceCheck{status: :done}) |> EvidenceRows.open?(:prices)
  end

  test "a prices row the User closed stays closed while the Price Check is checking or failed" do
    closed = EvidenceRows.new() |> EvidenceRows.toggle(:prices) |> EvidenceRows.toggle(:prices)

    for status <- [:checking, :failed] do
      refute closed |> EvidenceRows.follow_price_check(%PriceCheck{status: status}) |> EvidenceRows.open?(:prices)
    end
  end
end
