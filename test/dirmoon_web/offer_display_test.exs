defmodule DirmoonWeb.OfferDisplayTest do
  use ExUnit.Case, async: true

  alias DirmoonWeb.OfferDisplay

  test "one research shows the single price, paid once, and the months it stays valid from the day of payment" do
    offer = offer(%{single_price: "12", single_valid_months: 4})

    assert OfferDisplay.single_research(offer) == %{
             name: "One research",
             price: "$12",
             price_note: "paid once",
             summary: "One validation",
             validity: "Valid for 4 months",
             details: "To try dirmoon. Valid for 4 months from the day you pay."
           }

    assert %{validity: "Valid for 1 month", details: "To try dirmoon. Valid for 1 month from the day you pay."} =
             OfferDisplay.single_research(offer(%{single_valid_months: 1}))
  end

  test "the Bundle shows its price paid once, its researches and the months they stay valid from the day of payment" do
    offer = offer(%{bundle_price: "59", bundle_researches: 8, bundle_valid_months: 4})

    assert OfferDisplay.bundle(offer) == %{
             name: "Bundle of 8 researches",
             price: "$59",
             price_note: "paid once",
             summary: "8 validations",
             validity: "Valid for 4 months",
             details:
               "8 researches, valid for 4 months from the day you pay. Researches you haven't used by then are lost."
           }
  end

  test "a Bundle of one research valid for one month says both in the singular" do
    offer = offer(%{bundle_researches: 1, bundle_valid_months: 1})

    assert %{name: "Bundle of 1 research", summary: "1 validation", validity: "Valid for 1 month"} =
             OfferDisplay.bundle(offer)

    assert OfferDisplay.bundle(offer).details ==
             "1 research, valid for 1 month from the day you pay. A research you haven't used by then is lost."
  end

  test "a research includes up to its cap of competitor price checks, and nothing about briefs" do
    offer = offer(%{briefs_per_research: 5, price_checks_per_research: 4})

    assert OfferDisplay.research_includes(offer) == ["Up to 4 competitor price checks"]
  end

  test "a cap of one price check is said in the singular" do
    offer = offer(%{briefs_per_research: 1, price_checks_per_research: 1})

    assert OfferDisplay.research_includes(offer) == ["Up to 1 competitor price check"]
  end

  defp offer(overrides) do
    Map.merge(
      %{
        single_price: "10",
        single_valid_months: 6,
        bundle_price: "49",
        bundle_researches: 10,
        bundle_valid_months: 6,
        briefs_per_research: 3,
        price_checks_per_research: 3
      },
      overrides
    )
  end
end
