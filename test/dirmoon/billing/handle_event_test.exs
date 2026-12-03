defmodule Dirmoon.Billing.HandleEventTest do
  use Dirmoon.DataCase, async: true

  import Dirmoon.StripeEventFixtures
  import ExUnit.CaptureLog

  alias Dirmoon.Billing
  alias Dirmoon.Billing.Allowance
  alias Dirmoon.Billing.StripeEvent

  test "a paid Single Research checkout adds an Allowance of one research, valid for the configured months" do
    account = paying_account()
    session = checkout_session(account, %{})
    event = event("checkout.session.completed", session, unix_from_now(-60))

    assert Billing.handle_event(event) == :ok

    assert [allowance] = allowances_of(account)

    assert %Allowance{source: :single_research, researches: 1} = allowance
    assert allowance.stripe_reference == session["id"]
    assert allowance.valid_from == DateTime.from_unix!(event["created"])
    assert allowance.valid_until == DateTime.shift(allowance.valid_from, month: Billing.offer().single_valid_months)
  end

  test "a delayed payment that succeeds later adds the Single Research" do
    account = paying_account()
    session = checkout_session(account, %{})

    assert Billing.handle_event(event("checkout.session.async_payment_succeeded", session)) == :ok

    assert [%Allowance{source: :single_research, researches: 1}] = allowances_of(account)
  end

  test "a paid Bundle adds an Allowance of the Bundle's researches" do
    account = paying_account()
    session = bundle_session(account)

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok

    assert [%Allowance{source: :bundle} = allowance] = allowances_of(account)
    assert allowance.researches == Billing.offer().bundle_researches
    assert allowance.stripe_reference == session["id"]
  end

  test "a Bundle is valid from its payment for the configured calendar months" do
    account = paying_account()
    paid_at = ~U[2026-08-31 10:00:00Z]
    event = event("checkout.session.completed", bundle_session(account), DateTime.to_unix(paid_at))

    assert Billing.handle_event(event) == :ok

    assert [allowance] = allowances_of(account)
    assert allowance.valid_from == paid_at
    assert allowance.valid_until == DateTime.shift(paid_at, month: Billing.offer().bundle_valid_months)
  end

  test "a Bundle paid by a delayed method is added when the payment succeeds" do
    account = paying_account()

    assert Billing.handle_event(event("checkout.session.async_payment_succeeded", bundle_session(account))) == :ok

    assert [%Allowance{source: :bundle}] = allowances_of(account)
  end

  test "a Bundle's payment delivered in two events adds one Allowance" do
    account = paying_account()
    session = bundle_session(account)

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok
    assert Billing.handle_event(event("checkout.session.async_payment_succeeded", session)) == :ok

    assert [%Allowance{source: :bundle}] = allowances_of(account)
  end

  test "Subscription and invoice events are stored, processed and change nothing else" do
    account = paying_account()

    events = [
      event("invoice.paid", %{"id" => unique_stripe_invoice_id(), "customer" => account.stripe_customer_id}),
      event("customer.subscription.created", subscription_object(account)),
      event("customer.subscription.updated", subscription_object(account)),
      event("customer.subscription.deleted", subscription_object(account))
    ]

    assert Enum.map(events, &Billing.handle_event/1) == [:ok, :ok, :ok, :ok]

    assert events |> Enum.map(&stored_event/1) |> Enum.all?(&match?(%StripeEvent{processed_at: %DateTime{}}, &1))
    assert allowances_of(account) == []
  end

  test "every event is stored with its id, type and full payload as received" do
    account = paying_account()
    event = event("checkout.session.completed", checkout_session(account, %{}))

    assert Billing.handle_event(event) == :ok

    assert %StripeEvent{type: "checkout.session.completed", payload: payload} =
             Repo.get_by!(StripeEvent, stripe_event_id: event["id"])

    assert payload == event
  end

  test "an event type dirmoon doesn't use is stored and changes nothing else" do
    account = paying_account()
    event = event("customer.updated", %{"id" => account.stripe_customer_id, "object" => "customer"})

    assert Billing.handle_event(event) == :ok

    assert %StripeEvent{type: "customer.updated"} = Repo.get_by!(StripeEvent, stripe_event_id: event["id"])
    assert allowances_of(account) == []
  end

  test "an event delivered twice is stored once and adds one Allowance" do
    account = paying_account()
    event = event("checkout.session.completed", checkout_session(account, %{}))

    assert Billing.handle_event(event) == :ok
    assert Billing.handle_event(event) == :ok

    assert [_allowance] = allowances_of(account)
    assert [_stored] = stored_events(event)
  end

  test "two events for the same paid checkout add one Allowance" do
    account = paying_account()
    session = checkout_session(account, %{})

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok
    assert Billing.handle_event(event("checkout.session.async_payment_succeeded", session)) == :ok

    assert [_allowance] = allowances_of(account)
  end

  test "a checkout whose payment hasn't arrived yet adds nothing" do
    account = paying_account()
    session = checkout_session(account, %{"payment_status" => "unpaid"})

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok

    assert allowances_of(account) == []
  end

  test "a completed Checkout Session that is not a one-off payment adds nothing" do
    account = paying_account()
    session = checkout_session(account, %{"mode" => "subscription", "payment_intent" => nil})

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok

    assert allowances_of(account) == []
  end

  test "a paid checkout dirmoon didn't open for the Account adds nothing" do
    account = paying_account()
    other_account = insert(:account, unpaid_access: false)
    session = checkout_session(account, %{"client_reference_id" => to_string(other_account.id)})

    assert Billing.handle_event(event("checkout.session.completed", session)) == :ok

    assert allowances_of(account) == []
    assert allowances_of(other_account) == []
  end

  test "a paid checkout without a product that dirmoon didn't open is processed and adds nothing" do
    account = paying_account()
    session = checkout_session(account, %{"client_reference_id" => nil, "metadata" => %{}})
    event = event("checkout.session.completed", session)

    assert Billing.handle_event(event) == :ok

    assert %StripeEvent{processed_at: %DateTime{}} = stored_event(event)
    assert allowances_of(account) == []
  end

  test "an event for a Stripe Customer of no Account is stored and changes nothing else" do
    account = paying_account()

    events = [
      event("checkout.session.completed", checkout_session(account, %{"customer" => unique_stripe_customer_id()})),
      event("checkout.session.completed", bundle_session(account, %{"customer" => unique_stripe_customer_id()}))
    ]

    assert Enum.map(events, &Billing.handle_event/1) == [:ok, :ok]

    assert events |> Enum.flat_map(&stored_events/1) |> length() == 2
    assert allowances_of(account) == []
  end

  test "a processed event delivered again changes nothing, even with a different payload" do
    account = paying_account()
    event = event("checkout.session.completed", checkout_session(account, %{}))

    assert Billing.handle_event(event) == :ok

    second_delivery = put_in(event, ["data", "object", "id"], unique_stripe_reference())

    assert Billing.handle_event(second_delivery) == :ok

    assert [_one_allowance] = allowances_of(account)
    assert %StripeEvent{payload: ^event} = Repo.get_by!(StripeEvent, stripe_event_id: event["id"])
  end

  test "an event acted on is marked processed" do
    account = paying_account()
    event = event("customer.updated", %{"id" => account.stripe_customer_id, "object" => "customer"})

    assert Billing.handle_event(event) == :ok

    assert %StripeEvent{processed_at: %DateTime{}} = Repo.get_by!(StripeEvent, stripe_event_id: event["id"])
  end

  test "an event from a later monthly version of the same API release is read" do
    account = paying_account()
    event = %{event("checkout.session.completed", checkout_session(account, %{})) | "api_version" => "2026-09-30.endive"}

    assert Billing.handle_event(event) == :ok

    assert [_allowance] = allowances_of(account)
  end

  @tag :capture_log
  test "a paid checkout without its Customer is kept unprocessed and applied once a delivery can be read" do
    account = paying_account()
    readable = event("checkout.session.completed", checkout_session(account, %{}))
    unreadable = put_in(readable, ["data", "object", "customer"], nil)

    log = capture_log(fn -> assert Billing.handle_event(unreadable) == {:error, :unreadable_event} end)

    assert log =~ readable["id"]
    assert %StripeEvent{processed_at: nil, payload: ^unreadable} = stored_event(readable)
    assert allowances_of(account) == []

    assert Billing.handle_event(readable) == :ok
    assert Billing.handle_event(readable) == :ok

    assert [_one_allowance] = allowances_of(account)
    assert %StripeEvent{processed_at: %DateTime{}} = stored_event(readable)
  end

  test "a paid Bundle rendered with another API release, as a Dashboard endpoint sends it, is counted" do
    account = paying_account()
    event = %{event("checkout.session.completed", bundle_session(account)) | "api_version" => "2026-01-28.clover"}

    assert Billing.handle_event(event) == :ok

    assert [_allowance] = allowances_of(account)
    assert %StripeEvent{processed_at: %DateTime{}} = stored_event(event)
  end

  test "a paid checkout rendered with a version without a release name is counted" do
    account = paying_account()
    event = %{event("checkout.session.completed", checkout_session(account, %{})) | "api_version" => "2024-06-20"}

    assert Billing.handle_event(event) == :ok

    assert [_allowance] = allowances_of(account)
  end

  @tag :capture_log
  test "a paid checkout of another API version that lacks its Customer is refused, and the log names the version" do
    account = paying_account()

    event =
      "checkout.session.completed"
      |> event(checkout_session(account, %{}))
      |> Map.put("api_version", "2025-02-24.acacia")
      |> put_in(["data", "object", "customer"], nil)

    log = capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert log =~ event["id"]
    assert log =~ "2025-02-24.acacia"
    assert %StripeEvent{processed_at: nil} = stored_event(event)
    assert allowances_of(account) == []
  end

  @tag :capture_log
  test "a paid checkout event without its creation time is kept unprocessed and refused" do
    account = paying_account()
    event = Map.delete(event("checkout.session.completed", bundle_session(account)), "created")

    log = capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert log =~ "event time"
    assert %StripeEvent{processed_at: nil} = stored_event(event)
    assert allowances_of(account) == []
  end

  @tag :capture_log
  test "dirmoon's paid checkout without a product is kept unprocessed and applied once a delivery names it" do
    account = paying_account()
    readable = event("checkout.session.completed", bundle_session(account))
    unreadable = put_in(readable, ["data", "object", "metadata"], %{})

    log = capture_log(fn -> assert Billing.handle_event(unreadable) == {:error, :unreadable_event} end)

    assert log =~ readable["id"]
    assert %StripeEvent{processed_at: nil} = stored_event(readable)
    assert allowances_of(account) == []

    assert Billing.handle_event(readable) == :ok

    assert [%Allowance{source: :bundle}] = allowances_of(account)
  end

  @tag :capture_log
  test "dirmoon's paid checkout with an unknown product is kept unprocessed and refused" do
    account = paying_account()

    event =
      event("checkout.session.completed", checkout_session(account, %{"metadata" => %{"product" => "subscription"}}))

    log = capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert log =~ event["id"]
    assert %StripeEvent{processed_at: nil} = stored_event(event)
    assert allowances_of(account) == []
  end

  @tag :capture_log
  test "dirmoon's paid checkout whose metadata is not an object is kept unprocessed and refused" do
    account = paying_account()
    event = event("checkout.session.completed", checkout_session(account, %{"metadata" => nil}))

    capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert %StripeEvent{processed_at: nil} = stored_event(event)
  end

  test "a paid checkout whose event names no API version is counted" do
    account = paying_account()
    event = Map.delete(event("checkout.session.completed", checkout_session(account, %{})), "api_version")

    assert Billing.handle_event(event) == :ok

    assert [_allowance] = allowances_of(account)
  end

  @tag :capture_log
  test "a Checkout Session event without its object is kept unprocessed and refused" do
    event = %{event("checkout.session.completed", %{}) | "data" => %{}}

    log = capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert log =~ "without its object"
    assert %StripeEvent{processed_at: nil} = stored_event(event)
  end

  @tag :capture_log
  test "an event without an id is refused" do
    event = Map.delete(event("customer.updated", %{}), "id")

    log = capture_log(fn -> assert Billing.handle_event(event) == {:error, :unreadable_event} end)

    assert log =~ "without an id or type"
    assert Repo.aggregate(StripeEvent, :count) == 0
  end

  defp paying_account, do: insert(:account, unpaid_access: false, stripe_customer_id: unique_stripe_customer_id())

  defp allowances_of(account) do
    Allowance
    |> from(as: :allowance)
    |> where([allowance: allowance], allowance.account_id == ^account.id)
    |> Repo.all()
  end

  defp stored_event(%{"id" => stripe_event_id}), do: Repo.get_by!(StripeEvent, stripe_event_id: stripe_event_id)

  defp stored_events(%{"id" => stripe_event_id}) do
    StripeEvent
    |> from(as: :stripe_event)
    |> where([stripe_event: stripe_event], stripe_event.stripe_event_id == ^stripe_event_id)
    |> Repo.all()
  end

  defp subscription_object(account) do
    %{
      "id" => unique_stripe_subscription_id(),
      "object" => "subscription",
      "customer" => account.stripe_customer_id,
      "status" => "active",
      "items" => %{"object" => "list", "data" => []}
    }
  end
end
