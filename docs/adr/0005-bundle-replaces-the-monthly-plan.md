---
status: accepted
---

# A Bundle paid once replaces the monthly plan

The owner decided (2 Dec 2026) that the second way to pay is not a subscription: it is a Bundle, the configured number of researches (10) for one payment at the configured price, valid for the configured number of months (6) from the day it is paid. People validate a business idea in bursts, not every month, so a monthly charge would mostly produce cancellations after the first month. This amends ADR-0004: Allowances, Stripe's hosted Checkout and the webhook stay as decided there; the Subscription, its monthly Allowances and the customer portal go. Stripe had never been run when this was decided, so no subscriber exists to move.

## Considered options

- **Keep the monthly plan.** Recurring revenue and Stripe renews by itself, but it charges for months in which nothing is validated; rejected.
- **A Bundle that never expires.** Simplest to explain, but an unlimited promise on prepaid researches whose API cost can rise; rejected in favour of 6 months.
- **Keep the Subscription code, unreachable** (as the Brief code is). Nothing to delete, but its tests and its webhook branches would have to stay correct for a product that isn't sold; rejected, git keeps it.

## Consequences

- Both products are one-off payments, so Checkout's mode no longer tells them apart: dirmoon writes the product into the Checkout Session's `metadata` and reads it back from the event.
- Each Bundle keeps its own end date. Starting a Research Run spends from the Allowance that ends soonest; a Single Research, which never ends, is spent last. *Amended 3 Dec 2026:* the owner decided a Single Research ends too ("it should not be possible to keep them forever"): it is valid `single_valid_months` (6) from the day it is paid, `allowances.valid_until` is never empty, and Single Researches paid before that day got 6 months from their payment.
- No renewal: a customer who runs out comes back and buys again. There is no "Manage plan": Stripe can email a receipt (a Stripe setting, see `docs/stripe-setup.md`), and nothing can be changed or cancelled.
- Researches left in a Bundle when it ends are lost. The Billing screen shows each end date; dirmoon sends no reminder before it.
- The webhook needs only `checkout.session.completed` and `checkout.session.async_payment_succeeded`.
