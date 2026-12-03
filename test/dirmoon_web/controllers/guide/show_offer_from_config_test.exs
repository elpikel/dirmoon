defmodule DirmoonWeb.Controllers.Guide.ShowOfferFromConfigTest do
  use DirmoonWeb.ConnCase, async: false

  alias DirmoonWeb.GuideHTML

  test "a guide shows whatever price for one research the config holds", %{conn: conn} do
    configured = Application.fetch_env!(:dirmoon, Dirmoon.Billing)
    Application.put_env(:dirmoon, Dirmoon.Billing, Keyword.put(configured, :single_price, "12"))
    on_exit(fn -> Application.put_env(:dirmoon, Dirmoon.Billing, configured) end)

    for guide <- GuideHTML.guides() do
      document = conn |> get(~p"/guides/#{guide.slug}") |> html_response(200) |> LazyHTML.from_document()
      price = document |> LazyHTML.query("#guide-next-step-price") |> LazyHTML.text() |> String.split() |> Enum.join(" ")

      assert {guide.slug, price} == {guide.slug, "One research costs $12, paid once."}
    end
  end
end
