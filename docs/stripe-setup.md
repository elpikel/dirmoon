# Stripe setup

What to do in the Stripe Dashboard so dirmoon can take payments. Written from Stripe's documentation as read on 28 Nov and 2 Dec 2026 (`.claude/work/paid-access/stripe-notes.md` and `.claude/work/research-bundle/stripe-notes.md`); On 3 Dec 2026 both purchases were run once in a Stripe sandbox from a local server (test card, both products, payment counted on the Billing screen), with events forwarded by the Stripe CLI (`2026-11-18.endive`) and from a Dashboard endpoint through a tunnel (`2026-01-28.clover`). Live mode, receipts, refunds and tax have not been run. Points marked *unverified* are not stated on the Stripe pages read; check them in a sandbox first.

dirmoon sells two things, both paid once on Stripe's hosted Checkout (ADR-0004, ADR-0005): a Single Research and a Bundle. Nothing is a subscription, so nothing renews.

Do everything below once in a sandbox and once in live mode: Stripe keeps a separate product catalog, webhook endpoints and signing secrets for each.

## 1. The secret key

`STRIPE_SECRET_KEY` is Stripe's secret API key: `sk_test_…` in a sandbox, `sk_live_…` in live mode. dirmoon sends it as a Bearer token and only to `https://api.stripe.com`. Stripe recommends restricted keys (`rk_live_…`) in live mode; which permissions dirmoon's two calls (create a Customer, create a Checkout Session) need is not checked (*unverified*).

## 2. Two products, each with a one-time Price

Stripe advises a separate product for each offer that shows as its own row on a pricing page, because line items that share a product share its name and description on receipts and invoices. dirmoon's landing page and Billing screen show the single research and the bundle as two separate options, so this guide recommends **two products**, each with one Price. One product with two Prices also works for dirmoon, which reads only the Price ids, but then both receipts carry the same product name.

For each product, in the Dashboard: **More → Product catalog → + Add product**. Give it the name the customer should see on the receipt (for example the names the Billing screen uses), then add its price:

1. **Flat-rate pricing**, then **One time** (not **Recurring**). A localised Dashboard may word it differently, for example "One-off" (*unverified*).
2. The amount and the currency. dirmoon shows its prices in USD.
3. **Include tax in price**: the price's tax behaviour (see section 6). It can't be changed once set to inclusive or exclusive.
4. **Add product**.

Copy each Price id (`price_…`): the single research's into `STRIPE_PRICE_SINGLE`, the bundle's into `STRIPE_PRICE_BUNDLE`. Where the Dashboard shows a price's id is *unverified* (Stripe's pages don't say; it should be on the product's page next to each price, and `GET /v1/prices` lists them).

A price's amount can't be changed after it is created (Stripe words this for the API; whether the Dashboard locks the amount field is *unverified*): to change a price, create a new one, switch to its id in the environment, then archive the old one (⋯ next to the price → **Archive price**). A sandbox product copied to live mode (**Copy to live mode** on the product's page) gets new ids there.

**Two places for a price.** The amounts Stripe charges are in these Prices. The prices dirmoon shows (landing page, "Billing" screen) are `single_price` and `bundle_price` in `config :dirmoon, Dirmoon.Billing`; the number of researches a bundle gives is its `bundle_researches` and how long it stays valid from the day it is paid is `bundle_valid_months`. How long a single research stays valid is `single_valid_months`. dirmoon never reads the amount Stripe charged, so the prices must be kept equal by hand (ADR-0004).

## 3. The webhook endpoint

dirmoon learns about every payment only from Stripe's webhook. In the Dashboard, open the **Webhooks** tab in Workbench and click **Create an event destination**:

1. **Your account**.
2. **Payload format: Snapshot**, not Thin, although the form recommends Thin. dirmoon reads the whole Checkout Session from the event (`data.object`, with its `metadata`), which only snapshot events carry.
3. **API version:** leave what the form gives, the account's default. dirmoon reads a payment from an event of any API version (tried with `2026-01-28.clover` and `2026-11-18.endive`), so the endpoint's version doesn't have to match the one dirmoon sends its own requests with (`api_version` in `config :dirmoon, Dirmoon.Billing.Stripe.HTTP`). The version can't be changed after the endpoint is created.
4. **Events:** select exactly these two:
   - `checkout.session.completed`
   - `checkout.session.async_payment_succeeded` (a delayed payment method that succeeds later)
5. Destination type **Webhook endpoint**, and the **Endpoint URL** `https://<your domain>/webhooks/stripe`.

If a future API version moves a field dirmoon needs (the session's id, Customer, mode or payment status), the event is stored but not acted on: dirmoon answers 422 and logs the event's id and API version, and Stripe retries. Until 3 Dec 2026 dirmoon refused every event of another release than `endive`; a Dashboard endpoint gets the account's default version, so that refused real payments, and the check was removed.

Then copy the endpoint's signing secret (`whsec_…`) into `STRIPE_WEBHOOK_SECRET`: on the endpoint's page click **Reveal secret** (later **Click to reveal**). Each endpoint has its own secret, and the sandbox and live endpoints have different ones. Without it the webhook answers 503 and no payment is counted.

When dirmoon doesn't answer 2xx, Stripe tries again: in live mode for up to three days, with growing gaps; in a sandbox three times over a few hours. An event can also be sent again by hand: **Resend** in the Dashboard for up to 15 days after it was created, or `stripe events resend <event_id> --webhook-endpoint=<endpoint_id>` for up to 30 days. An event dirmoon has already processed changes nothing when it comes again.

## 4. Receipts

dirmoon sends no receipt and asks Checkout for no post-payment invoice (Stripe prices post-purchase invoices for one-time payments separately). The customer gets Stripe's receipt by email only when all of these hold:

- **Settings → Business → Customer emails**, under **Payments**, **Successful payments** is on (https://dashboard.stripe.com/settings/emails). Stripe doesn't email receipts otherwise.
- The payment has an email to send to. dirmoon creates each Account's Stripe Customer with the User's email, which Stripe uses when the payment has no receipt email of its own.
- The account's public business details are filled in: legal business name, support address, support email and privacy policy URL.
- The payment is in live mode. Test payments never get an automatic receipt; to see one, open the payment under **Payments**, then **Receipt history → ⋯ → Send receipt**.

For a delayed payment method Stripe sends the receipt once the payment has succeeded.

## 5. What dirmoon doesn't hear about

dirmoon listens for the two events above and nothing else, so:

- **A refund doesn't take researches back.** A refund sends `refund.created` and `charge.refunded`, and no Checkout Session event, so dirmoon never hears of it and the Allowance stays (ADR-0004: there is no refund rule). Stripe doesn't return its fee on a refunded payment.
- **A session that isn't `paid` adds nothing.** dirmoon adds researches only for a payment-mode session whose `payment_status` is `paid`. Any other status, `unpaid` or `no_payment_required`, is stored, marked processed and changes nothing, and Stripe gets 200, so it isn't sent again. Whether a 100% discount gives `no_payment_required` is *unverified* (Stripe's description of that value names only setup mode and billing cycle anchors), and dirmoon's checkout sends no discount or promotion-code field. Don't turn on promotion codes or discounts that can bring a price to zero: such a purchase could add no research.
- **A delayed payment that fails** (`checkout.session.async_payment_failed`) or **a checkout left unpaid until it expires** (`checkout.session.expired`) adds nothing, which is right; dirmoon tells nobody about it.

## 6. VAT and Stripe Tax

Off by default: `automatic_tax: false` in `config :dirmoon, Dirmoon.Billing.Stripe.HTTP`, so Checkout charges the Price's amount and no tax is worked out. To turn it on, set up Stripe Tax first, then set `automatic_tax: true`; dirmoon then asks Checkout for automatic tax and saves the billing address Checkout collects on the Customer (`customer_update[address]=auto`). Stripe Tax needs:

1. The head office address, at https://dashboard.stripe.com/settings/tax.
2. A preset product tax code (or a tax code on each product).
3. A default tax behaviour, or a tax behaviour on each Price. With **exclusive** tax is added on top of the price, so the customer pays more than the price dirmoon shows; with **inclusive** they pay the price shown.
4. A registration with each tax authority you collect for, added under Tax → Locations. Stripe collects tax only where a registration exists.

Whether tax settings and registrations are separate for sandbox and live is *unverified*; check both.

## 7. Trying it locally

Locally the Stripe CLI forwards events, and no Dashboard endpoint is needed. `--forward-to` needs the events named with `--events` (the CLI exits with an error otherwise, from Stripe CLI v1.51.0):

```sh
stripe login
stripe listen --latest \
  --events checkout.session.completed,checkout.session.async_payment_succeeded \
  --forward-to localhost:4000/webhooks/stripe
```

It prints `Ready! Your webhook signing secret is whsec_… (^C to quit)`: export that as `STRIPE_WEBHOOK_SECRET` (it stays the same between restarts), with a sandbox `STRIPE_SECRET_KEY`, `STRIPE_PRICE_SINGLE` and `STRIPE_PRICE_BUNDLE`, and restart the server. `--latest` sends events in the latest API version instead of the account's default; if an event is answered 422, the server log names its `api_version` and what was missing.

Accounts signed up in dev after the paying change have Unpaid Access (Accounts that existed before that migration have none and need no change here), so to try paying with a newer Account, take it off first (`iex -S mix`, then `Dirmoon.Billing.set_unpaid_access("you@example.com", false)`). Then open "Billing", buy, and pay on Stripe's page with the test card `4242 4242 4242 4242`, any future expiry date and any three-digit CVC (sandbox only). With the CLI, Checkout sends you back to the "Billing" screen at once instead of waiting for the webhook, so the screen may still be confirming the payment when you arrive; it updates when the event comes in.

`stripe trigger` makes sandbox objects with Stripe's own sample data. A session made that way carries neither dirmoon's `client_reference_id` (the Account id) nor its `metadata[product]`, and its Customer belongs to no Account, so it adds no research: dirmoon marks it processed and changes nothing. (Whether the CLI has a `checkout.session.completed` fixture, and whether it can be given custom metadata, is *unverified*.) Use a real checkout to test a payment.

## 8. Going live

1. **Stripe, in live mode:** the two products with their one-time Prices (new ids, see section 2), a webhook endpoint with Snapshot payloads, the pinned API version and the two events (its own signing secret, section 3), receipt emails turned on with the business details filled in (section 4) and, if wanted, Stripe Tax (section 6).
2. **The server's environment:** `STRIPE_SECRET_KEY` (live), `STRIPE_PRICE_SINGLE`, `STRIPE_PRICE_BUNDLE` and `STRIPE_WEBHOOK_SECRET`. The first three work only together: with one missing, "Buy one research" and "Buy the bundle" answer "Payments aren't set up yet." `STRIPE_PRICE_MONTHLY` is no longer read; rename it to `STRIPE_PRICE_BUNDLE` and give it the bundle's Price id.
3. **Start charging new Accounts:** remove `config :dirmoon, Dirmoon.Accounts, new_accounts_unpaid: true` from `config/prod.exs`. While that line is there, every Account signed up in production gets Unpaid Access and never sees a payment.
4. **Accounts that already have Unpaid Access keep it.** To make one pay, unmark it in the production container: `bin/dirmoon rpc 'IO.inspect(Dirmoon.Billing.set_unpaid_access("user@example.com", false))'`.
5. Deploy: step 2 takes effect on a restart, step 3 only with a newly built release (`config/prod.exs` is compiled into it). Then make the first real purchase: buy one research with a real card and check that it shows on the "Billing" screen and that the receipt arrives. In Stripe, the endpoint's deliveries (Workbench → Webhooks) should all be answered 200.
