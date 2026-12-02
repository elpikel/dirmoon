defmodule DirmoonWeb.Controllers.Billing.CheckoutTest do
  use DirmoonWeb.ConnCase, async: true

  import Mox

  alias Dirmoon.Accounts.Membership

  test "choosing one research sends the User to Stripe's checkout for the Single Research", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    success_url = url(~p"/app/billing?paid=1")
    cancel_url = url(~p"/app/billing")
    account_id = account.id

    expect(Dirmoon.StripeMock, :create_checkout_session, 1, fn %{
                                                                 product: :single_research,
                                                                 account_id: ^account_id,
                                                                 success_url: ^success_url,
                                                                 cancel_url: ^cancel_url
                                                               } ->
      checkout_session("cs_test_single")
    end)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "single_research"})

    assert redirected_to(conn) == "https://checkout.stripe.com/c/pay/cs_test_single"
  end

  test "choosing the Bundle sends the User to Stripe's checkout for the Bundle", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    account_id = account.id

    expect(Dirmoon.StripeMock, :create_checkout_session, 1, fn %{product: :bundle, account_id: ^account_id} ->
      checkout_session("cs_test_bundle")
    end)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "bundle"})

    assert redirected_to(conn) == "https://checkout.stripe.com/c/pay/cs_test_bundle"
  end

  test "an Account that holds a Bundle with researches left can buy another Bundle", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)

    insert(:bundle_allowance, account: account)

    expect(Dirmoon.StripeMock, :create_checkout_session, 1, fn %{product: :bundle} ->
      checkout_session("cs_test_second_bundle")
    end)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "bundle"})

    assert redirected_to(conn) == "https://checkout.stripe.com/c/pay/cs_test_second_bundle"
  end

  test "without Stripe keys on the server either checkout says payments aren't set up", %{conn: conn} do
    for product <- ["single_research", "bundle"] do
      %{conn: conn} = log_in_paying_user(conn)
      expect(Dirmoon.StripeMock, :create_checkout_session, 1, fn _request -> {:error, :not_configured} end)

      conn = post(conn, ~p"/app/billing/checkout", %{"product" => product})

      assert redirected_to(conn) == ~p"/app/billing"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Payments aren't set up yet."
    end
  end

  test "when Stripe refuses the checkout the Billing screen says it didn't work, without Stripe's details",
       %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    expect(Dirmoon.StripeMock, :create_checkout_session, 1, fn _request ->
      {:error, {:stripe_refused, %{status: 400, body: %{"error" => %{"message" => "No such price"}}}}}
    end)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "bundle"})

    assert redirected_to(conn) == ~p"/app/billing"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) == "That didn't work. Please try again."
  end

  test "the monthly plan is no longer sold: choosing it is sent back to the Billing screen and nothing goes to Stripe",
       %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "subscription"})

    assert redirected_to(conn) == ~p"/app/billing"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) == "That didn't work. Please try again."
  end

  test "an unknown product is sent back to the Billing screen and nothing goes to Stripe", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    conn = post(conn, ~p"/app/billing/checkout", %{"product" => "free_month"})

    assert redirected_to(conn) == ~p"/app/billing"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) == "That didn't work. Please try again."
  end

  test "a checkout without a product is sent back to the Billing screen and nothing goes to Stripe", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    conn = post(conn, ~p"/app/billing/checkout", %{})

    assert redirected_to(conn) == ~p"/app/billing"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) == "That didn't work. Please try again."
  end

  test "there is no customer portal: posting to its old address finds no route", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    assert Phoenix.Router.route_info(DirmoonWeb.Router, "POST", "/app/billing/portal", "localhost") == :error
    assert conn |> post("/app/billing/portal") |> response(404)
  end

  test "a signed-out visitor is sent to sign in and nothing goes to Stripe", %{conn: conn} do
    for product <- ["single_research", "bundle"] do
      conn = post(conn, ~p"/app/billing/checkout", %{"product" => product})

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  defp log_in_paying_user(conn) do
    account = insert(:account, unpaid_access: false, stripe_customer_id: unique_stripe_customer_id())
    user = insert(:user, memberships: [%Membership{account: account}])
    %{conn: log_in_user(conn, user), account: account}
  end

  defp checkout_session(id),
    do: {:ok, %{result: %{id: id, url: "https://checkout.stripe.com/c/pay/" <> id}, raw: %{"id" => id}}}
end
