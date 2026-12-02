defmodule Dirmoon.Billing.StripeEvent do
  @moduledoc """
  A Stripe webhook event exactly as received (ADR-0004): its id, type and
  full JSON payload, stored on its first delivery. `processed_at` is set once
  dirmoon has acted on it; an event stored but not processed (it couldn't be
  read) is tried again on the next delivery. The unique `stripe_event_id`
  keeps one row per event.

  `read/2` says what an event means for dirmoon, reading the fields where
  API version `2026-11-18.endive` puts them.
  """
  use Ecto.Schema

  import Ecto.Changeset

  @payment_types ~w(checkout.session.completed checkout.session.async_payment_succeeded)

  @payment_mode "payment"
  @paid_status "paid"

  schema "stripe_events" do
    field :stripe_event_id, :string
    field :type, :string
    field :payload, :map
    field :processed_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(%{} = payload) do
    %__MODULE__{}
    |> change(stripe_event_id: text(payload["id"]), type: text(payload["type"]), payload: payload)
    |> validate_required([:stripe_event_id, :type, :payload])
  end

  @doc """
  What the event changes, as `{:ok, change}`:

    * `%{change: :payment, product:, stripe_customer_id:, client_reference_id:,
      stripe_reference:, paid_at:}` for a paid Checkout Session in payment
      mode (`checkout.session.completed` or, for a delayed payment method,
      `checkout.session.async_payment_succeeded`); `product` is the
      session's `metadata.product` as sent (nil when missing), `paid_at` the
      event's creation time. Which product it names, and whether dirmoon
      opened the session, is for the caller to judge
    * `%{change: :none}` for anything else: another type (`invoice.paid` and
      `customer.subscription.*` too), an unpaid or not payment-mode
      Checkout Session

  or `{:error, %{change: :payment, reason: text}}` when a paid session lacks
  a field it needs, or `{:error, %{change: :api_version, reason: text}}`
  when a Checkout Session event was rendered with another API release than
  `api_release` (the name after the dot of the pinned version, e.g.
  `"endive"`; Stripe's monthly versions within a release don't break
  fields, so only the release is compared). `reason` names the fields and
  the version, never other values.
  """
  def read(%{"type" => type} = event, api_release) when type in @payment_types do
    case release_of(event["api_version"]) do
      ^api_release ->
        read_object(event)

      _other_release ->
        {:error,
         %{
           change: :api_version,
           reason: "rendered with API version #{inspect(event["api_version"])}, not release #{api_release}"
         }}
    end
  end

  def read(_other, _api_release), do: {:ok, %{change: :none}}

  defp read_object(%{"data" => %{"object" => %{} = session}} = event), do: read_checkout(session, event["created"])

  defp read_object(_without_object), do: unreadable("a Checkout Session event without its object")

  defp release_of(api_version) when is_binary(api_version) do
    case String.split(api_version, ".", parts: 2) do
      [_date, release] -> release
      [_no_release] -> nil
    end
  end

  defp release_of(_missing), do: nil

  defp read_checkout(%{"mode" => @payment_mode, "payment_status" => @paid_status} = session, created) do
    with %{"id" => id, "customer" => stripe_customer_id} when is_binary(id) and is_binary(stripe_customer_id) <- session,
         %DateTime{} = paid_at <- time(created) do
      {:ok,
       %{
         change: :payment,
         product: product(session),
         stripe_customer_id: stripe_customer_id,
         client_reference_id: session["client_reference_id"],
         stripe_reference: id,
         paid_at: paid_at
       }}
    else
      _missing -> unreadable("a paid Checkout Session without its id, Customer or event time")
    end
  end

  defp read_checkout(_not_paid, _created), do: {:ok, %{change: :none}}

  defp product(%{"metadata" => %{"product" => product}}), do: product
  defp product(_without_product), do: nil

  defp unreadable(reason), do: {:error, %{change: :payment, reason: reason}}

  defp time(unix_seconds) when is_integer(unix_seconds), do: DateTime.from_unix!(unix_seconds)
  defp time(_missing), do: nil

  defp text(value) when is_binary(value), do: value
  defp text(_missing), do: nil
end
