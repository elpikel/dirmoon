defmodule DirmoonWeb.BillingLiveOfferFromConfigTest do
  use DirmoonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Dirmoon.Accounts.Membership

  test "the Bundle shows whatever price, researches and months the config holds", %{conn: conn} do
    configured = Application.fetch_env!(:dirmoon, Dirmoon.Billing)

    Application.put_env(
      :dirmoon,
      Dirmoon.Billing,
      Keyword.merge(configured, bundle_price: "59", bundle_researches: 8, bundle_valid_months: 4)
    )

    on_exit(fn -> Application.put_env(:dirmoon, Dirmoon.Billing, configured) end)

    account = insert(:account, unpaid_access: false)
    user = insert(:user, memberships: [%Membership{account: account}])

    {:ok, view, _html} = conn |> log_in_user(user) |> live(~p"/app/billing")

    assert has_element?(view, "#bundle-option h2", "Bundle of 8 researches")
    assert has_element?(view, "#bundle-price", "$59")
    assert has_element?(view, "#bundle-details", "8 researches, valid for 4 months from the day you pay.")
  end
end
