# dirmoon: where it is and where it is going

Written 27 November 2026; "Today" and stage 3 updated on 28 November 2026, when paid access was built, and "Today" and stage 4 again the same day, when the welcome emails were built; "Today" and stage 2 updated on 30 November 2026, when the results screen started leading with the answer and the owner decided worldwide research and export; "Today" and stage 2 again on 1 December 2026, when worldwide research was built, and "Today" again that day, when page plans (Briefs) were removed from the app; "Today", stages 3 and 4 and the open decisions on 2 December 2026, when a Bundle replaced the monthly plan (ADR-0005). What dirmoon is today comes from the code and the README. The direction comes from the owner's answers on that day. The order of the stages and the items inside them are a proposal, marked as such, for the owner to change.

## The direction, as the owner set it

- **Idea validation stays the core.** dirmoon's first job is to answer "is this idea worth building?" before anything is built. Watching a live site is an add-on for people who went on to build.
- **Three audiences:** people testing ideas, small business owners with a site, and freelancers and agencies who do SEO for several client sites.
- **Paid through Stripe, and nothing is free:** every user pays before they use dirmoon, either $10 for a single research to try it, or a Bundle of researches paid once. (The owner first chose a monthly subscription; on 2 December 2026 a Bundle replaced it, ADR-0005.)
- **A site watch, later:** dirmoon keeps checking a site and emails its owner a list of things to improve.
- **Undecided:** whether dirmoon ever builds or publishes pages again, or stays an adviser that writes the plan and the text.

## Today

dirmoon is built and tested, and is not live yet.

What a person can do with it:

- **Test an idea.** Describe a business in a sentence and pick a country (and a city), or the whole world. dirmoon finds what people really type into Google, how often, what an ad click costs and who holds Google's first page, groups that into Niches, and answers plainly whether people search for the idea: it names one Niche to start with and sorts the rest into ones to go for, harder ones and ones to skip.
- **Check what competitors charge.** For a Niche, dirmoon opens competitors' pages and lists the prices they publish.
- **Get a Brief: no longer offered.** Since 1 December 2026 dirmoon only validates the idea: a Niche can't be chosen and no page plan is written or shown. The Brief code stays, unreachable, and stored Briefs stay in the database.
- **Check an existing site: no longer offered.** Since 1 December 2026 the new research form asks for no website, so every research is a New Idea. The site reading (up to 50 pages, then what to fix in plain English) stays in the code and in Existing Site runs already stored, but can't be started.
- **Pay for it.** Buy one research for $10 or a Bundle, $49 for 10 researches, each valid 6 months from the day it is paid (the single research too since 3 December 2026; nothing can be kept for ever); both are one-off payments on Stripe's own Checkout pages. The "Billing" screen shows the researches left and the day each ends. There is nothing to manage or cancel, and dirmoon makes no invoices: Stripe emails a receipt when that setting is on in Stripe (see `docs/stripe-setup.md`). Each research includes up to 3 competitor price checks (the brief cap stays in config, shown nowhere). Paying was run in Stripe's sandbox on 3 December 2026 (both purchases counted), not yet live.
- **Get two emails about using dirmoon.** A user who ticks the box when signing up gets a welcome one day later and four checks before building a business seven days later, once they have signed in. A link in each email stops them for good.

How it works today, and what that limits:

| Today | What it limits |
|---|---|
| Every research is started by hand and happens once | Nothing is checked again later; nobody is told when something changes |
| A research targets one country (and optionally a city) or the whole world | A whole-world research counts searches worldwide but reads Google's first page from one configured country (the United States), and its worldwide requests have never been sent to DataForSEO live |
| Results live only on the results screen | They can't be shared, printed, emailed or opened in a spreadsheet |
| Every research records what it cost dirmoon in API fees, and no screen shows it, to anyone | The owner reads a research's cost only from the server console or the database |
| Anyone can sign up, with an emailed link; every research is paid for, except in an Account the owner marks Unpaid Access, and each has a cap on price checks | Paying has run only in Stripe's sandbox (3 December 2026); researches left in a Bundle when it ends are lost, with no reminder; a refund in Stripe doesn't take a research back; no VAT is charged |
| Nothing groups work by site | Awkward for someone looking after several clients' sites |
| The only emails are sign-in and email-change links and, for a user who ticks the box when signing up, two fixed emails about using dirmoon | No results or reminders reach the owner outside the app |
| Only part of OpenAI (starting ideas, grouping, labelling Google's first pages) and part of DataForSEO (phrase ideas, Google's first pages) have run on real data; the rest of OpenAI (Briefs, competitor prices, "Read my site", page matching), the rest of DataForSEO, and the speed check were built from their documentation, and Stripe has run only in its sandbox | Those have never been run against the live services |

## The stages

### Stage 1. Go live and prove it on real data

The aim: dirmoon runs on dirmoon.com and its results are checked against reality.

- Deploy on Coolify with the production keys, mail through Brevo.
- Run the first real researches: one new idea, one existing site. Compare each Run's recorded cost, read from the console, with what the services actually charged.
- Run dirmoon on dirmoon.com and fix what its own Site Scan reports.
- Fix what the live services expose. Their clients have only ever met test stand-ins, so expect surprises.

Done when: a stranger can sign up, run a research and get a result that holds up, and the owner knows what one research costs.

### Stage 2. Make the idea check something people come back to

The aim: the core product is good enough that people use it for their next idea too. Everything in this stage is a proposal, except the two items marked owner-decided.

- Worldwide research: built on 1 December 2026 (owner-decided on 30 November), not live yet. A research with no country counts searches worldwide; Google's first page is read as seen from one configured country.
- Compare ideas side by side: last month's idea next to this week's, by demand and competition.
- Check an idea again later and see what changed since the first research.
- Share and export the results: a link for a partner or a client, a PDF, an email and a spreadsheet. Owner-decided on 30 November 2026, for later.
- Collect what the first users get stuck on, and fix that before adding anything else.

Done when: people who tested one idea come back to test a second.

### Stage 3. Charge for it

The aim: dirmoon pays for the data it buys. The owner chose a monthly subscription and a one-off research, then on 2 December 2026 replaced the subscription with a Bundle paid once (ADR-0005).

Built on 28 November 2026, not live yet (ADR-0004):

- One research for $10 paid once, which never expires, and one monthly plan, $49 for 10 researches a month that don't carry over. Replaced on 2 December 2026 by the Bundle (ADR-0005).
- No free research: starting one spends a paid research. An Account the owner marks Unpaid Access is the only exception.
- Caps per research: up to 3 briefs and up to 3 competitor price checks.
- Stripe's own pages for paying, and Stripe's customer portal to change the card or cancel. Stripe makes an invoice for each month of the plan; a one-off payment gets a receipt. The portal and the invoices went with the plan on 2 December 2026.
- The "Plan" screen, and a pricing section on the landing page. The screen was renamed "Billing" on 1 December 2026.

Built on 2 December 2026, not live yet (ADR-0005):

- A Bundle in place of the monthly plan: $49 paid once for 10 researches, valid 6 months from the day it is paid. Both the Bundle and the single research are one-off payments on Stripe's Checkout.
- Starting a research spends whatever ends soonest. Researches left when a Bundle ends are lost. No reminder before a Bundle ends. Since 3 December 2026 a single research ends too, 6 months from the day it is paid (before that it never expired and was spent last).
- The "Billing" screen shows the researches left and each Bundle's end date. No customer portal and no "Manage plan": nothing can be changed or cancelled.
- No invoices: Stripe emails a receipt when that setting is on in Stripe (see `docs/stripe-setup.md`).

Still open:

- Run it once against Stripe's sandbox, then live (see `docs/stripe-setup.md`).
- VAT: Stripe Tax is off, so no tax is charged; turning it on needs tax registrations and a choice of whether the prices include tax.
- What happens on a refund: a refund in Stripe doesn't take a research back.
- Terms and privacy pages (the owner supplies them).

Done when: a user can buy a single research or a Bundle, use it up and buy again without the owner's help, against Stripe's live service.

### Stage 4. The site watch

The aim: someone who built their site keeps getting told what to improve, without opening dirmoon. The owner asked for this; how it works is a proposal.

- The owner of a site switches the watch on for it.
- dirmoon scans the site again on a schedule and compares the result with last time.
- An email lists what to fix first, what got better and what got worse, in the same plain English as the "Your site" screen.

Done when: a site owner gets a useful email every period and can act on it without logging in.

Already built to start from: sending scheduled emails from a job, at most once each, a user's agreement to them, and a signed link that stops them (the welcome emails).

To decide first: how often it runs, whether each check buys the paid keyword data again or only refreshes what is free (the page reads, the speed test), and how it is paid for.

### Stage 5. Several sites, several people

The aim: a freelancer or an agency can run dirmoon for all their clients. Everything in this stage is a proposal.

- Several sites under one Account, each with its own researches, scans and watch.
- Several people in one Account.
- A report per client that can be sent on as it is.
- Plans priced by the number of watched sites.

Done when: one person can look after ten client sites from one Account.

## Decisions still open

- **Pages:** does dirmoon ever build and publish the page, or does it stop at the Brief? The first version cut publishing.
- **Pricing:** decided (27 Nov 2026): a single research for $10 as a one-off payment, to try dirmoon, and one plan at $49 a month for 10 researches. Changed on 2 December 2026 (ADR-0005): the plan became a Bundle, $49 paid once for 10 researches valid 6 months. Built with caps of 3 briefs and 3 competitor price checks per research, set in config. Still open: whether the price includes VAT, and what a refund does.
- **The watch:** how often, what it re-buys, who can switch it on.
- **Google's verification** of the sign-in app: without it people see a warning and Google caps the app at 100 users. It needs a privacy policy page and a short video.
- **Name and logo:** the handover lists both as unconfirmed; the crescent is a stand-in.
- **Language of the app:** English today; the audience is global.
- **Order of the stages:** since nothing is to be free, charging (stage 3) has to be in place before strangers can sign up, so it moves ahead of stage 2 and becomes part of going live, unless dirmoon first goes live for the owner alone.
