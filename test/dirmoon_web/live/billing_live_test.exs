defmodule DirmoonWeb.BillingLiveTest do
  use DirmoonWeb.ConnCase, async: true

  import Dirmoon.StripeEventFixtures
  import Phoenix.LiveViewTest

  alias Dirmoon.Accounts.Membership
  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Billing

  test "the Billing screen is the app's Billing screen", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#app-context", "/ billing")
    assert has_element?(view, "#app-nav #nav-billing[aria-current=page]", "Billing")
    assert has_element?(view, "#app-main #billing-screen")
  end

  test "the status row says how many researches are left", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account, researches: 3, valid_until: days_from_now(20))

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#app-status #billing-status-line", "You have 3 researches left.")
  end

  test "with one research left the status row says so in the singular", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:allowance, account: account, researches: 1)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#billing-status-line", "You have 1 research left.")
  end

  test "with no research left the status row asks how the User wants to pay", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#billing-status-line", "You have no research left. Pick how you want to pay.")
  end

  test "an Account that needs no payment is told so, and can still pay", %{conn: conn} do
    %{conn: conn} = log_in_user_of(conn, insert(:account, unpaid_access: true))

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#billing-status-line", "Your account doesn't need to pay.")
    assert has_element?(view, "#single-research-checkout")
    assert has_element?(view, "#bundle-checkout")
  end

  test "the researches left are listed by the day they end, soonest first, a single research like a Bundle's",
       %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    ends_later = insert(:bundle_allowance, account: account, valid_until: days_from_now(150))
    single = insert(:allowance, account: account, source: :single_research, valid_until: days_from_now(200))
    ends_sooner = insert(:bundle_allowance, account: account, researches: 3, valid_until: days_from_now(20))
    insert(:run, account: account, allowance: ends_sooner)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert held_rows(view) == [
             "2 researches, valid until #{day(ends_sooner.valid_until)}",
             "#{ends_later.researches} researches, valid until #{day(ends_later.valid_until)}",
             "1 research, valid until #{day(single.valid_until)}"
           ]

    assert has_element?(view, "#researches-until-#{ends_sooner.valid_until |> DateTime.to_date() |> Date.to_iso8601()}")
    assert has_element?(view, "#researches-until-#{single.valid_until |> DateTime.to_date() |> Date.to_iso8601()}")
    refute render(view) =~ "expire"
  end

  test "two Bundles ending on the same day at different times are listed as one row with their researches summed",
       %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    end_day = Date.add(Date.utc_today(), 30)
    morning = insert(:bundle_allowance, account: account, valid_until: DateTime.new!(end_day, ~T[09:00:00], "Etc/UTC"))
    evening = insert(:bundle_allowance, account: account, valid_until: DateTime.new!(end_day, ~T[17:00:00], "Etc/UTC"))

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert held_rows(view) == ["#{morning.researches + evening.researches} researches, valid until #{day(end_day)}"]
    assert has_element?(view, "#researches-until-#{Date.to_iso8601(end_day)}")
  end

  test "one research left in a Bundle and two single ones ending the same day are worded to their count",
       %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    bundle = insert(:bundle_allowance, account: account, researches: 1, valid_until: days_from_now(30))
    singles_end = days_from_now(90)
    insert_list(2, :allowance, account: account, source: :single_research, valid_until: singles_end)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert held_rows(view) == [
             "1 research, valid until #{day(bundle.valid_until)}",
             "2 researches, valid until #{day(singles_end)}"
           ]
  end

  test "the list of researches left sits between the payment notice and the two ways to pay", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:allowance, account: account, researches: 1)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    ids =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#billing-screen > [id]")
      |> Enum.flat_map(&LazyHTML.attribute(&1, "id"))

    assert ids == ["payment-may-be-counted", "researches-held", "billing-options"]
  end

  test "with no research left no list is shown", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account, valid_from: days_from_now(-200), valid_until: days_from_now(-1))

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    refute has_element?(view, "#researches-held")
    assert has_element?(view, "#billing-status-line", "You have no research left. Pick how you want to pay.")
  end

  test "an Account that needs no payment sees no list of researches left", %{conn: conn} do
    account = insert(:account, unpaid_access: true)
    insert(:bundle_allowance, account: account)
    %{conn: conn} = log_in_user_of(conn, account)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    refute has_element?(view, "#researches-held")
  end

  test "a paid Bundle is listed with the day it ends as soon as Stripe's event adds it", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")
    paid_at = DateTime.utc_now(:second)
    ends = DateTime.shift(paid_at, month: Billing.offer().bundle_valid_months)

    assert Billing.handle_event(event("checkout.session.completed", bundle_session(account), DateTime.to_unix(paid_at))) ==
             :ok

    assert held_rows(view) == ["#{Billing.offer().bundle_researches} researches, valid until #{day(ends)}"]
  end

  test "the status line and the list never talk of a plan or of a month", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    text =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#app-status, #researches-held, #app-context")
      |> Enum.map_join(" ", &LazyHTML.text/1)

    refute text =~ ~r/\bplan\b|this month/i
  end

  test "the two ways to pay show the configured prices and what a research includes", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)
    offer = Billing.offer()

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#single-research-option", "One research")
    assert has_element?(view, "#single-research-price", "$#{offer.single_price}")
    assert has_element?(view, "#single-research-option", "paid once")
    assert has_element?(view, "#bundle-option h2", "Bundle of #{offer.bundle_researches} researches")
    assert has_element?(view, "#bundle-price", "$#{offer.bundle_price}")
    assert has_element?(view, "#bundle-option", "paid once")

    assert has_element?(
             view,
             "#bundle-details",
             "#{offer.bundle_researches} researches, valid for #{offer.bundle_valid_months} months from the day you pay."
           )

    refute has_element?(view, "#billing-options", "a month")

    for option <- ~w(single-research bundle) do
      assert has_element?(
               view,
               "##{option}-includes li",
               "Up to #{offer.price_checks_per_research} competitor price checks"
             )

      refute has_element?(view, "##{option}-includes li", "scan of your site")
    end
  end

  test "each way to pay is a form posting its product to checkout with the CSRF token", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    for {form, product} <- [{"#single-research-checkout", "single_research"}, {"#bundle-checkout", "bundle"}] do
      assert has_element?(view, "form#{form}[method=post][action='/app/billing/checkout']")
      assert has_element?(view, "#{form} input[type=hidden][name=product][value=#{product}]")
      assert has_element?(view, "#{form} input[type=hidden][name=_csrf_token]")
      assert has_element?(view, "#{form} button[type=submit]")
    end
  end

  test "buying the Bundle is the one primary action", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, "#bundle-checkout button[data-variant=lime]", "Buy the bundle")
    assert has_element?(view, "#single-research-checkout button[data-variant=outline]", "Buy one research")

    assert view |> render() |> LazyHTML.from_document() |> LazyHTML.query("#app-main [data-variant=lime]") |> Enum.count() ==
             1
  end

  test "the two ways to pay stack on a narrow screen and sit side by side on a wide one", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert has_element?(view, ~s(#billing-options[class~="grid"][class~="min-[720px]:grid-cols-2"]))
    refute has_element?(view, ~s(#billing-options[class~="grid-cols-2"]))
  end

  test "an Account without Allowances sees no plan state and no Manage plan", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    refute has_element?(view, "#plan-state-card")
    refute has_element?(view, "#plan-state")
    refute has_element?(view, "#manage-plan")
    refute has_element?(view, "#app-main", "Manage plan")
  end

  test "an Account holding Allowances sees no plan state and no Manage plan", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account)
    insert(:allowance, account: account)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    refute has_element?(view, "#plan-state-card")
    refute has_element?(view, "#plan-state")
    refute has_element?(view, "#manage-plan")
    refute has_element?(view, "#app-main", "Manage plan")
  end

  test "coming back from a payment that isn't counted yet says it is being confirmed", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert has_element?(view, "#payment-confirming[role=status]", "I'm confirming your payment…")
    refute has_element?(view, "#payment-received")
  end

  test "while a payment is being confirmed the status row doesn't ask the User to pay", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert has_element?(view, "#billing-status-line", "You have no research left.")
    refute has_element?(view, "#billing-status-line", "Pick how you want to pay")
  end

  test "the research shows as soon as Stripe's event adds it", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert Billing.handle_event(event("checkout.session.completed", checkout_session(account, %{}))) == :ok

    assert has_element?(view, "#payment-received[role=status]", "Payment received.")
    assert has_element?(view, "#billing-status-line", "You have 1 research left.")
    refute has_element?(view, "#payment-confirming")
  end

  test "a paid Bundle shows as received with its researches as soon as Stripe's event adds it", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert Billing.handle_event(event("checkout.session.completed", bundle_session(account))) == :ok

    assert has_element?(view, "#payment-received[role=status]", "Payment received.")
    assert has_element?(view, "#billing-status-line", "You have #{Billing.offer().bundle_researches} researches left.")
    refute has_element?(view, "#payment-confirming")
  end

  test "a Subscription event keeps saying the payment is being confirmed", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert Billing.handle_event(event("customer.subscription.created", subscription_object(account))) == :ok

    assert has_element?(view, "#payment-confirming", "I'm confirming your payment…")
    refute has_element?(view, "#payment-received")
  end

  test "coming back with researches already left doesn't claim the payment arrived", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:allowance, account: account, researches: 1)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert has_element?(
             view,
             "#payment-may-be-counted[role=status]",
             "If your payment isn't counted below yet, it will be as soon as Stripe confirms it."
           )

    refute has_element?(view, "#payment-confirming")
    refute has_element?(view, "#payment-received")
  end

  test "with researches already left the payment shows as received once Stripe's event adds it", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:allowance, account: account, researches: 1)
    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert Billing.handle_event(event("checkout.session.completed", checkout_session(account, %{}))) == :ok

    assert has_element?(view, "#payment-received", "Payment received.")
    assert has_element?(view, "#billing-status-line", "You have 2 researches left.")
    refute has_element?(view, "#payment-may-be-counted")
  end

  test "an update outside a payment's return re-reads the screen without a payment notice", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert Billing.handle_event(event("checkout.session.completed", checkout_session(account, %{}))) == :ok

    assert has_element?(view, "#billing-status-line", "You have 1 research left.")
    refute has_element?(view, "#payment-received")
  end

  test "coming back from a payment grants nothing by itself", %{conn: conn} do
    %{conn: conn, account: account, user: user} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    assert has_element?(view, "#billing-status-line", "You have no research left.")
    assert Billing.researches_left(Scope.for_user(user, account)) == 0
  end

  test "an Account that needs no payment sees no payment notice when coming back", %{conn: conn} do
    %{conn: conn} = log_in_user_of(conn, insert(:account, unpaid_access: true))

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    refute has_element?(view, "#payment-confirming")
    refute has_element?(view, "#payment-may-be-counted")
  end

  test "the screen never names the internal terms for what was paid", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    insert(:bundle_allowance, account: account)

    {:ok, view, _html} = live(conn, ~p"/app/billing?paid=1")

    text = view |> element("#app-main") |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()
    refute text =~ ~r/allowance|unpaid access|credit|quota|balance|tier|package|trial/i
  end

  test "another Account's Bundle is not listed and its researches are not counted", %{conn: conn} do
    %{conn: conn, account: account} = log_in_paying_user(conn)
    single = insert(:allowance, account: account, researches: 1)
    insert(:bundle_allowance, account: insert(:account, unpaid_access: false), valid_until: days_from_now(40))

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    assert held_rows(view) == ["1 research, valid until #{day(single.valid_until)}"]
    assert has_element?(view, "#billing-status-line", "You have 1 research left.")
  end

  test "a signed-out visitor is sent to sign in", %{conn: conn} do
    assert {:error, {:redirect, %{to: path}}} = live(conn, ~p"/app/billing")

    assert path == ~p"/users/log-in"
  end

  test "the Billing screen never mentions page plans or briefs", %{conn: conn} do
    %{conn: conn} = log_in_paying_user(conn)

    {:ok, view, _html} = live(conn, ~p"/app/billing")

    text = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()
    refute text =~ ~r/\bbriefs?\b/i
    refute text =~ ~r/page plans?/i
  end

  defp log_in_paying_user(conn) do
    account = insert(:account, unpaid_access: false, stripe_customer_id: unique_stripe_customer_id())
    log_in_user_of(conn, account)
  end

  defp log_in_user_of(conn, account) do
    user = insert(:user, memberships: [%Membership{account: account}])
    %{conn: log_in_user(conn, user), account: account, user: user}
  end

  defp subscription_object(account) do
    %{
      "id" => unique_stripe_subscription_id(),
      "object" => "subscription",
      "customer" => account.stripe_customer_id,
      "status" => "active",
      "cancel_at_period_end" => false,
      "cancel_at" => nil,
      "items" => %{"object" => "list", "data" => []}
    }
  end

  defp days_from_now(days), do: :second |> DateTime.utc_now() |> DateTime.shift(day: days)

  defp day(date_time), do: Calendar.strftime(date_time, "%-d %B %Y")

  defp held_rows(view) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query("#researches-held li")
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))
  end
end
