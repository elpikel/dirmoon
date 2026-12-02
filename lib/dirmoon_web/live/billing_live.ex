defmodule DirmoonWeb.BillingLive do
  @moduledoc """
  The Billing screen (`/app/billing`, ADR-0004, ADR-0005): the
  researches the Account has left and the two ways to pay (a Single
  Research and a Bundle) from
  `Dirmoon.Billing.offer/0`, worded by `DirmoonWeb.OfferDisplay` (as on the
  landing page), each a plain form posting to
  `DirmoonWeb.BillingController`, which sends the User on to Stripe. Both
  buttons are always there: a Bundle can be bought again. Above them, the
  researches left are listed by the day they end
  (`Dirmoon.Billing.researches_by_expiry/1`), soonest first, then those that
  don't expire; with nothing left there is no list. An Account with Unpaid
  Access is told it doesn't need to pay, sees no list, and can still pay.

  Stripe sends the User back with `?paid=1`, which grants nothing. The screen
  listens for the Account's billing updates (`Dirmoon.Billing.subscribe/1`)
  and re-reads the researches left and their list on each. With no research left when the screen opened, the
  payment can't have been counted yet: it says the payment is being
  confirmed. With researches already left it can't tell, so it says the
  payment is counted once Stripe confirms it. Either way it says the payment
  was received only once an update has raised the researches left above what
  they were when the screen opened.
  """
  use DirmoonWeb, :live_view

  alias Dirmoon.Billing
  alias Dirmoon.Format
  alias DirmoonWeb.OfferDisplay

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:billing} context="billing">
      <:status>
        <span id="billing-status-line">{status_sentence(@researches_left, @payment_notice)}</span>
      </:status>
      <section id="billing-screen" class="flex flex-col gap-5 px-7 pt-6 pb-8 max-sm:px-4">
        <h1 class="sr-only">Billing</h1>
        <.payment_notice :if={@payment_notice} notice={@payment_notice} />
        <.researches_held :if={@researches_by_expiry != []} held={@researches_by_expiry} />

        <div id="billing-options" class="grid max-w-[900px] gap-4 min-[720px]:grid-cols-2">
          <.payment_option
            id="single-research"
            option={OfferDisplay.single_research(@offer)}
            research_includes={OfferDisplay.research_includes(@offer)}
          >
            <:action>
              <.checkout_form
                id="single-research-checkout"
                product="single_research"
                variant="outline"
              >
                Buy one research
              </.checkout_form>
            </:action>
          </.payment_option>

          <.payment_option
            id="bundle"
            option={OfferDisplay.bundle(@offer)}
            research_includes={OfferDisplay.research_includes(@offer)}
          >
            <:action>
              <.checkout_form id="bundle-checkout" product="bundle" variant="lime">
                Buy the bundle
              </.checkout_form>
            </:action>
          </.payment_option>
        </div>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    scope = socket.assigns.current_scope

    if connected?(socket), do: Billing.subscribe(scope)

    researches_left = Billing.researches_left(scope)
    payment_return? = params["paid"] == "1"

    {:ok,
     socket
     |> assign(
       page_title: "Billing",
       offer: Billing.offer(),
       payment_return?: payment_return?,
       researches_left_at_mount: researches_left,
       payment_notice: notice_at_mount(payment_return?, researches_left)
     )
     |> assign_researches(researches_left)}
  end

  @impl true
  def handle_info({:billing_updated, _account_id}, socket) do
    scope = socket.assigns.current_scope
    researches_left = Billing.researches_left(scope)

    {:noreply,
     socket
     |> assign(:payment_notice, notice_after_update(socket.assigns, researches_left))
     |> assign_researches(researches_left)}
  end

  defp assign_researches(socket, researches_left) do
    assign(socket,
      researches_left: researches_left,
      researches_by_expiry: Billing.researches_by_expiry(socket.assigns.current_scope)
    )
  end

  attr :notice, :atom, required: true

  defp payment_notice(assigns) do
    ~H"""
    <p
      id={notice_id(@notice)}
      role="status"
      class="m-0 flex max-w-[900px] items-start gap-2.5 rounded-tile border border-app-line-strong bg-app-raised px-5 py-3.5 text-[15px] leading-normal text-on-app"
    >
      <.icon
        :if={@notice == :confirming}
        name="hero-arrow-path"
        class="mt-0.5 size-5 shrink-0 text-on-app-2 motion-safe:animate-spin"
      />
      <.icon
        :if={@notice == :received}
        name="hero-check-circle"
        class="mt-0.5 size-5 shrink-0 text-app-good"
      />
      <.icon
        :if={@notice == :may_be_counted}
        name="hero-information-circle"
        class="mt-0.5 size-5 shrink-0 text-on-app-2"
      />
      <span>{notice_text(@notice)}</span>
    </p>
    """
  end

  attr :held, :list, required: true, doc: "from `Dirmoon.Billing.researches_by_expiry/1`"

  defp researches_held(assigns) do
    ~H"""
    <section
      id="researches-held"
      class="flex max-w-[900px] flex-col gap-2.5 rounded-tile border border-app-line-strong bg-app-raised px-5 py-4"
    >
      <h2 class="m-0 font-mono text-[11px] font-normal uppercase tracking-[0.1em] text-on-app-muted">
        Researches left
      </h2>
      <ul class="m-0 flex list-none flex-col divide-y divide-app-line p-0">
        <li
          :for={held <- @held}
          id={held_id(held)}
          class="flex items-center gap-2.5 py-2 text-[15px] leading-normal text-on-app first:pt-0 last:pb-0"
        >
          <.icon name={held_icon(held)} class="size-4 shrink-0 text-on-app-muted" />
          <span>{held_text(held)}</span>
        </li>
      </ul>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :option, :map, required: true, doc: "a way to pay from `DirmoonWeb.OfferDisplay`"
  attr :research_includes, :list, required: true
  slot :action, required: true

  defp payment_option(assigns) do
    ~H"""
    <article
      id={"#{@id}-option"}
      class="flex flex-col gap-4 rounded-tile border border-app-line-strong bg-app-raised px-5 py-5 transition-colors duration-150 hover:border-on-app-muted"
    >
      <div class="flex flex-col gap-1">
        <h2 class="m-0 text-[17px] leading-snug font-bold">{@option.name}</h2>
        <p class="m-0 flex items-baseline gap-2">
          <span id={"#{@id}-price"} class="text-2xl leading-tight font-bold tracking-[-0.02em]">
            {@option.price}
          </span>
          <span class="text-sm text-on-app-2">{@option.price_note}</span>
        </p>
      </div>
      <p id={"#{@id}-details"} class="m-0 text-sm leading-normal text-on-app-2">{@option.details}</p>
      <div class="flex flex-col gap-2">
        <span class="font-mono text-[11px] uppercase tracking-[0.1em] text-on-app-muted">
          Each research includes:
        </span>
        <ul id={"#{@id}-includes"} class="m-0 flex list-none flex-col gap-1.5 p-0">
          <li
            :for={included <- @research_includes}
            class="flex items-start gap-2 text-sm leading-normal text-on-app-2"
          >
            <.icon name="hero-check-mini" class="mt-0.5 size-4 shrink-0 text-on-app-muted" />
            <span>{included}</span>
          </li>
        </ul>
      </div>
      <div class="mt-auto">{render_slot(@action)}</div>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :product, :string, required: true
  attr :variant, :string, required: true
  slot :inner_block, required: true

  defp checkout_form(assigns) do
    ~H"""
    <.form for={%{}} id={@id} action={~p"/app/billing/checkout"}>
      <input type="hidden" name="product" value={@product} />
      <.button variant={@variant} size="large" type="submit" class="w-full">
        {render_slot(@inner_block)}
      </.button>
    </.form>
    """
  end

  defp notice_at_mount(false, _researches_left), do: nil
  defp notice_at_mount(true, :unlimited), do: nil
  defp notice_at_mount(true, 0), do: :confirming
  defp notice_at_mount(true, _some_left), do: :may_be_counted

  defp notice_after_update(%{payment_return?: true, researches_left_at_mount: before}, now)
       when is_integer(before) and is_integer(now) and now > before, do: :received

  defp notice_after_update(%{payment_notice: notice}, _researches_left), do: notice

  defp notice_id(:confirming), do: "payment-confirming"
  defp notice_id(:received), do: "payment-received"
  defp notice_id(:may_be_counted), do: "payment-may-be-counted"

  defp notice_text(:confirming), do: "I'm confirming your payment…"
  defp notice_text(:received), do: "Payment received."

  defp notice_text(:may_be_counted),
    do: "If your payment isn't counted below yet, it will be as soon as Stripe confirms it."

  defp held_id(%{valid_until: nil}), do: "researches-without-end"
  defp held_id(%{valid_until: valid_until}), do: "researches-until-#{Date.to_iso8601(valid_until)}"

  defp held_icon(%{valid_until: nil}), do: "hero-check-circle-mini"
  defp held_icon(%{valid_until: _ends}), do: "hero-clock-mini"

  defp held_text(%{researches_left: count, valid_until: nil}),
    do: "#{researches(count)} #{Format.plural(count, %{one: "that doesn't expire", other: "that don't expire"})}"

  defp held_text(%{researches_left: count, valid_until: valid_until}),
    do: "#{researches(count)}, valid until #{Calendar.strftime(valid_until, "%-d %B %Y")}"

  defp researches(count), do: "#{count} #{Format.plural(count, %{one: "research", other: "researches"})}"

  defp status_sentence(:unlimited, _notice), do: "Your account doesn't need to pay."
  defp status_sentence(0, :confirming), do: "You have no research left."
  defp status_sentence(0, _notice), do: "You have no research left. Pick how you want to pay."

  defp status_sentence(count, _notice), do: "You have #{researches(count)} left."
end
