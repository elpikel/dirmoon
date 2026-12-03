defmodule DirmoonWeb.Controllers.Page.HomeOfferFromConfigTest do
  use DirmoonWeb.ConnCase, async: false

  test "the pricing section shows whatever prices and numbers the config holds", %{conn: conn} do
    configured = Application.fetch_env!(:dirmoon, Dirmoon.Billing)

    Application.put_env(
      :dirmoon,
      Dirmoon.Billing,
      Keyword.merge(configured,
        single_price: "12",
        single_valid_months: 3,
        bundle_price: "59",
        bundle_researches: 8,
        bundle_valid_months: 4,
        briefs_per_research: 5,
        price_checks_per_research: 4
      )
    )

    on_exit(fn -> Application.put_env(:dirmoon, Dirmoon.Billing, configured) end)

    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing-single-research-price") |> squish() == "$12"
    assert document |> LazyHTML.query("#pricing-single-research-validity") |> squish() == "Valid for 3 months"
    assert document |> LazyHTML.query("#pricing-bundle-price") |> squish() == "$59"
    assert document |> LazyHTML.query("#pricing-bundle h3") |> squish() == "8 validations"
    assert document |> LazyHTML.query("#pricing-bundle-validity") |> squish() == "Valid for 4 months"
  end

  defp squish(node) do
    node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end
end
