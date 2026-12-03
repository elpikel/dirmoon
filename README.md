# dirmoon

dirmoon turns a plain-language business description into a ranked list of search niches worth going after: whether people search for the idea, which niches to go for, which are harder and which to skip, and who you'd compete with on Google's first page. It validates the idea; it writes no page plan (brief) and builds no page. It answers "does anyone search for this?" before anything is built.

## Status

v1 is built: the research pipeline (seven steps shown; the eighth, the brief, exists in code only), the three screens (new research, run progress, results) plus the landing page and the runs list, and the site scan with its "Your site" screen. The results screen opens with a plain answer to "does anyone search for this?" (almost nobody, yes but not many, or yes), the topic that is your best chance on Google and its reasons, and sorts every topic into ones to go for, harder ones (Google's first page is hard to get onto, or wasn't checked) and ones to skip (almost nobody searches); there is no rating. The new research form asks only for the business description, country (or "Whole world": searches counted worldwide, Google's first page read as seen from one configured country), language and, optionally, a city (not with the whole world; when several cities share the name it asks which one before starting), never for a website: every research it starts is a New Idea. Existing Site runs already stored still open with their site scan, which reads up to 50 of its pages, asks Google PageSpeed how it does on a phone and asks DataForSEO how many pages Google holds, whether there is a Google Business Profile and how many sites link to it. Then the "Your site" screen explains in plain English what to fix: whether Google can find and read the site, whether each page says what it is about, whether it works on a phone, whether it looks like a real business, and which topics people search for have no page on it. You don't need to connect any Google account. On the results screen you can check what a niche's direct competitors charge: dirmoon opens up to five of their pages from Google's first page and lists the prices they publish, each linked to the page it came from. For an existing site it also compares your page for that topic with theirs. dirmoon does not build, host or publish a page, and since 1 December 2026 it no longer writes a brief either: the "Page plans" screens, the button that wrote one and every mention of it were removed from the app, the emails and the landing page. The brief code (`Dirmoon.Pages`, `BriefWriter`, the `WriteBrief` worker) stays in the repo, unreachable, and briefs already stored stay in the database. The product spec and design are in [`docs/design/README.md`](docs/design/README.md).

Every research is paid for, through Stripe (ADR-0004, ADR-0005). A User buys one research for $10 or a bundle of 10 researches for $49, each paid once and valid for 6 months from the day it is paid; a research not used by then is lost. Nothing renews and nothing is charged again: a User who runs out buys again, and can buy another bundle while one still holds researches. Both are paid on Stripe's own pages. The "Billing" screen shows how many researches are left and lists them by the day they end, soonest first, then those that don't expire. Starting a research spends one from whatever ends soonest, a single research last; with none left the new research screen says so and links to the Billing screen. Each research includes up to 3 competitor price checks. An Account the owner marks Unpaid Access starts researches without paying. The landing page has a pricing section. The prices and numbers here are the ones in `config :dirmoon, Dirmoon.Billing`.

The sign-up forms no longer show the checkbox that offered two emails about using dirmoon (removed 29 Nov 2026), so for now no new User agrees to them and none are sent. For a User who has agreed, there are two emails: one day later a welcome that says what dirmoon answers and how to start a first research, and seven days later four checks to make before building a business. Both close with a "Stop these emails" link, and neither states a price. They go out only once you have signed in at least once; an email whose day comes before your first sign-in is not sent. That link opens a page that stops both with one button, and mail programs that offer their own stop button use the same link. Stopping is final: ticking the box again doesn't turn the emails back on. Sign-in links still arrive.

Not exercised yet:

- Run live so far, and only these: Run 10 (25 Nov 2026, in the dev database) recorded DataForSEO `phrase_ideas` and `serp_top10` requests and OpenAI `seeds`, `filter_and_group` and `label_serp` calls, with their costs. Not known to have run live, built from their documentation: the other OpenAI calls (Briefs, competitor prices, "Read my site" drafts, the matching of a site's pages), the other DataForSEO requests (search volumes as a separate request, ranked phrases, the `site:` page count, Business Profile, linking sites) and Google PageSpeed.
- Whole-world research (no country, 1 Dec 2026) was built from DataForSEO's documentation and has never been sent live: phrase ideas and search volumes are then asked for with no `location_code`, which the documentation says gives "worldwide results". Unverified: whether such a request may still carry `language_code` (it does), and how DataForSEO works out a worldwide ad click price. Check the first real whole-world research: open its `phrase_ideas` and `search_volumes` rows in `api_requests` and look at the stored request (no `location_code`) and raw response (volumes and `cpc` that make sense for the whole world, no error in the task status).
- Stripe has been run in a sandbox only. On 3 Dec 2026 both purchases were run once in a Stripe sandbox from a local server (test card, both products, payment counted on the Billing screen), with events forwarded by the Stripe CLI (`2026-11-18.endive`) and from a Dashboard endpoint through a tunnel (`2026-01-28.clover`). Live mode, receipts, refunds and tax have not been run.
- The competitor price check and the site scan read real web pages in dev and prod (they need no credentials); they have only been tested against stubs.

## Stack

Elixir ~> 1.17, Phoenix 1.8 with LiveView 1.2, Ecto and PostgreSQL, Tailwind v4, Req for HTTP. Oban runs the eight pipeline steps on the `pipeline` queue, the site scan on the `site_scan` queue, the two welcome emails on the `mail` queue and, every minute, a sweep that fails work whose job a restart lost on the `maintenance` queue; LazyHTML parses the web pages dirmoon reads. External services: OpenAI (the LLM), DataForSEO, Google PageSpeed Insights and Stripe (payments). The interface is in English; Seeds, Phrases and Briefs are in the run's market language. A run can target any country DataForSEO's keyword data covers, in any language it accepts: both lists are fetched from DataForSEO (free requests) and cached in the database. Tests use Mox and ExMachina; checks use Styler, Credo and ex_slop.

## Setup and run

You need Elixir 1.17 or newer and a local PostgreSQL.

```sh
mix setup        # deps, database, assets
mix phx.server   # http://localhost:4000
```

Sign up on the landing page. The sign-in link arrives in the dev mailbox at [`/dev/mailbox`](http://localhost:4000/dev/mailbox).

The welcome emails land in the same mailbox, one day and seven days after you sign up with the box ticked, and once you have signed in. A dev database set up before this change needs `mix ecto.migrate` first. To see one without waiting, start the server with `iex -S mix phx.server` (the dev mailbox lives in the server's memory, so a separate `iex -S mix` shell would not show there) and send it from that shell:

```elixir
user = Dirmoon.Accounts.get_user_by_email("you@example.com")
base_url = DirmoonWeb.Endpoint.url()

links = %{
  app_url: base_url <> "/app",
  stop_url: base_url <> "/emails/stop/" <> DirmoonWeb.WelcomeEmailToken.sign(user),
  mark_url: base_url <> "/images/email-mark.png"
}

Dirmoon.WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links})
```

Use `kind: :guide` for the second email. It sends only to a User who ticked the box at sign-up, has signed in once with the link and hasn't stopped the emails; it answers `:sent`, or `{:skipped, reason}` with `:no_user`, `:never_signed_in`, `:not_agreed`, `:stopped` or `:already_sent`. Each email is sent once per User: after this the scheduled job finds it sent and skips it, and a second call answers `{:skipped, :already_sent}`.

## Configuration

Dev runs with no environment variables: demo adapters stand in for OpenAI and DataForSEO (PageSpeed has none and is simply not configured; and demo data never describes your real site, so the site scan's outside checks and the page matching say they were not done), and the app shows a "TEST DATA" banner naming the services still on demo data. Setting a service's variables switches that service to its real client, in dev too. The app does not read a `.env` file: export the variables in the shell that starts the server (a variable that is set but not exported never reaches it). Tests ignore these variables.

| Variable | Turns on | Without it |
|---|---|---|
| `OPENAI_API_KEY` | Real Seeds, filtering and grouping, SERP labels, Briefs, competitor prices and the matching of a site's pages to its niches from OpenAI | Dev: demo answers; no page matching. Prod: the step fails with "No OpenAI API key"; the site scan notes the matching as not done |
| `OPENAI_MODEL` | Another OpenAI model than `gpt-6.2-sol`; it must have prices in `config/config.exs` | `gpt-6.2-sol` |
| `DATAFORSEO_LOGIN` + `DATAFORSEO_PASSWORD` (both) | Real phrase ideas, volumes and SERP top 10 from DataForSEO, the full lists of countries and languages a run can target, where an existing site ranks (Step 6), and the site scan's indexed page count, Business Profile and linking sites | Dev: demo data, and only the United States, the United Kingdom and Poland with English and Polish; no demo data about your site (Step 6 uses only the run's own first pages, the scan notes those checks as not done). Prod: the step fails with "No DataForSEO credentials", and with no lists stored the new research screen says DataForSEO isn't configured and can't start a run |
| `PAGESPEED_API_KEY` | The site scan's phone speed and phone-usability check of the home page, with Google PageSpeed Insights (dirmoon's own Google Cloud API key; `.env.example` says how to create one) | The scan notes that phone speed wasn't checked |
| `STRIPE_SECRET_KEY` + `STRIPE_PRICE_SINGLE` + `STRIPE_PRICE_BUNDLE` (all three) | Paying through Stripe: Stripe's secret key and the ids of the single research's Price and the bundle's Price (both one-time). `STRIPE_PRICE_BUNDLE` replaced `STRIPE_PRICE_MONTHLY`, which nothing reads any more: an environment that still has `STRIPE_PRICE_MONTHLY` must rename it | Dev and prod: "Buy one research" and "Buy the bundle" come back with "Payments aren't set up yet." |
| `STRIPE_WEBHOOK_SECRET` | Checking that a webhook request comes from Stripe (the endpoint's signing secret, `whsec_…`) | `POST /webhooks/stripe` answers 503, so no payment is counted |
| `DATABASE_URL`, `SECRET_KEY_BASE` | Prod database and cookie signing (required) | Prod does not start |
| `PHX_HOST`, `POOL_SIZE` | Prod host, database pool size | `example.com`, `10` |
| `PORT` | HTTP port, read in every environment | `4000` |
| `PHX_SERVER` | Starts the web server in a release | A release starts without serving HTTP |
| `ECTO_IPV6`, `DNS_CLUSTER_QUERY` | IPv6 database socket, DNS clustering | IPv4, no clustering |

Step by step for the Google variable (`PAGESPEED_API_KEY`): [`docs/google-setup.md`](docs/google-setup.md).

**LLM:** `Dirmoon.LLM.OpenAI` calls the Responses API with strict Structured Outputs. A call's cost is its token usage times the per-model prices in `config :dirmoon, Dirmoon.LLM.OpenAI` (`prices`, USD per million tokens); a model with no prices there is refused, so add its prices before setting `OPENAI_MODEL` to it.

**Paying:** step by step for the Stripe Dashboard (the two one-time Prices, the webhook endpoint and its two events, receipts, tax, trying it locally, going live): [`docs/stripe-setup.md`](docs/stripe-setup.md). The offer itself is in `config :dirmoon, Dirmoon.Billing` in `config/config.exs`: `single_price` and `bundle_price` (USD, as shown on the landing page and the Billing screen; the amounts charged are in Stripe's Prices, so a price change means changing both), `bundle_researches` (researches a bundle holds), `bundle_valid_months` (how long a bundle stays valid from the day it is paid), `briefs_per_research` and `price_checks_per_research` (the caps of one research). `config :dirmoon, Dirmoon.Billing.Stripe.HTTP` holds the pinned `api_version` and `automatic_tax` (Stripe Tax, off).

**Unpaid Access:** `new_accounts_unpaid` in `config :dirmoon, Dirmoon.Accounts` gives every Account signed up from then on Unpaid Access. It is `true` in dev and, while payments are off, in production (`config/prod.exs`); remove that line to charge again. It does nothing for Accounts that already exist: the migration that adds the column gives every existing Account no Unpaid Access, so they have no research left (see Deploy). The owner marks (or unmarks, with `false`) an Account by the email of its User from the server console. In the production container:

```sh
bin/dirmoon rpc 'IO.inspect(Dirmoon.Billing.set_unpaid_access("owner@example.com", true))'
```

It prints `{:ok, %Dirmoon.Accounts.Account{…}}` when the Account was marked, or `{:error, :not_found}` when no User has that email or the User has no Account. Without `IO.inspect`, `rpc` prints nothing, so a mistyped email would look like success. In dev, run `iex -S mix` and then `Dirmoon.Billing.set_unpaid_access("owner@example.com", true)`, which shows the same answer.

**API cost:** every run records what its paid requests cost (`api_requests.cost`), and no screen shows it, to any Account. The owner reads a run's cost from the console. In the production container:

```sh
bin/dirmoon rpc 'IO.inspect(Dirmoon.Research.run_cost(Dirmoon.Repo.get!(Dirmoon.Research.Run, RUN_ID)))'
```

In dev, run `iex -S mix` and then `Dirmoon.Research.run_cost(Dirmoon.Repo.get!(Dirmoon.Research.Run, RUN_ID))`. `RUN_ID` is the number in the run's address (`/app/runs/RUN_ID`); the answer is a `Decimal` in USD. Or, in SQL, every run at once: `select run_id, sum(cost) from api_requests group by run_id order by run_id;`

**Analytics:** the landing page is counted with Plausible, through dirmoon's own domain so blockers don't drop it: `/js/stats.js` serves Plausible's script and `/api/event` forwards the events (`DirmoonWeb.AnalyticsController`). The Plausible host is set in `config/prod.exs` (`config :dirmoon, DirmoonWeb.AnalyticsController, plausible_host:`); dev and test have none, so nothing is counted there. Only the landing page and the sample report's pages (`/sample-report`, whose HTML files carry the script tag themselves) load the script: sign-in and stop links carry a token in their address and must never be counted. Besides page views it sends these named events:

| Event | When | Custom properties |
|---|---|---|
| `Sign Up` | a sign-up form is submitted | `form`: `hero` or `closing` |
| `Sign In` | the "Sign in" link is clicked | `place`: `nav` |
| `Pricing` | the "Pricing" link is clicked | `place`: `nav` |
| `Scroll` | a landing section first comes into view (once per section and page view) | `section`: `hero`, `journey-launch`, `journey-demand`, `journey-click-price`, `journey-competition`, `journey-competitor-prices`, `journey-arrival`, `pricing`, `closing` |
| `Sample Report` | a landing link to the sample report is clicked | `place`: `nav` or `journey` |
| `How It Works` | "How it works" in the menu is clicked | `place`: `nav` |
| `Guides` | a link to the guides, or to one guide, is clicked | `place`: `nav`, `sample-report` or `guides` (the menu on each of those pages), or `guide` (the "More guides" list under a guide) |

Seven names live in one place, `@analytics_events` in `DirmoonWeb.PageHTML`, and all but `Scroll` are tagged in the landing markup (`DirmoonWeb.PageHTML.analytics_event/2`). The sample report's pages and the guides carry the menu's events too, with `place` = `sample-report` and `guides`; a guide's links to the sample report send `Sample Report` with `place` = `guide`. `Scroll` is sent by `assets/js/track_sections.js`, which reads its name from the hero's `data-scroll-event` and the section from each `data-track-section` mark. `Pricing` has only the `place` property, with no `plan`, because nothing in the pricing section can be clicked. Each event must be added as a goal, and each custom property (`form`, `place`, `section`) as a custom property, in the Plausible dashboard, or it isn't shown.

**Mailer:** production sends sign-in links and the welcome emails through Brevo and does not start without `BREVO_API_KEY`. `MAIL_FROM` is the sender address (default `hello@dirmoon.com`); it must be a sender verified in Brevo. Dev keeps the local mailbox at `/dev/mailbox`.

**Tunables** in `config/config.exs`:

- `serp_phrase_limit`: how many of the top kept phrases get a SERP check.
- `serp_max_age_days`: how old a stored SERP snapshot may be and still be reused.
- `market_lists_max_age_days`: how old the stored lists of countries and languages may get before they are fetched again (30). A failed fetch keeps the stored lists.
- `grouping_phrase_limit`: how many phrases go to the LLM for filtering and grouping.
- `config :dirmoon, Dirmoon.Markets`, `first_page_country_for_world` ("US"): a research with no country (the whole world) counts searches worldwide, but Google has no worldwide first page, so its first pages are read as seen from this country. It must be in the stored country list, or a whole-world research can't be started. Each run keeps the country it used, so changing this doesn't relabel old runs.
- `config :dirmoon, Dirmoon.Niches`: the cut-offs behind the results' answer and the go / harder / skip sorting, in monthly searches. A Niche below `skip_below` (100) is one to skip; the answer says people search for the idea from `many_from` (10,000). A run judged on its city (a run with a city where at least one kept search has a city figure) uses `city_skip_below` (10) and `city_many_from` (1,000). A whole-world run uses `skip_below` and `many_from`; there are no worldwide cut-offs. Nothing is stored from them, so a change re-sorts every run, old ones included.
- `price_check_page_limit`: how many competitor pages one price check reads (5).
- `site_scan_page_limit`: how many pages one site scan reads (50).
- `site_scan_stale_after_minutes`: how long a scan may go without storing anything before the "Your site" screen offers to run it again (15).
- `ranked_phrases_limit`: how many of the phrases a site ranks for Step 6 buys from DataForSEO (1000).

## Deploy

The `Dockerfile` builds a release image. On start the container runs pending migrations, then serves plain HTTP on port 4000; HTTPS is the proxy's job (the app redirects to HTTPS from the proxy's `X-Forwarded-Proto` header). On Coolify: add the GitHub repository as an application with the Dockerfile build pack and port 4000, add a PostgreSQL database, set the domain, and set these variables:

- `DATABASE_URL`: the database's internal URL, as Coolify shows it.
- `SECRET_KEY_BASE`: the output of `mix phx.gen.secret`.
- `PHX_HOST`: the domain, without `https://` (default `dirmoon.com`).
- `BREVO_API_KEY` and, to change the sender, `MAIL_FROM`: see Mailer above.
- The service keys from `.env.example`, without `export`, including the four Stripe variables: `STRIPE_SECRET_KEY`, `STRIPE_PRICE_SINGLE`, `STRIPE_PRICE_BUNDLE` and `STRIPE_WEBHOOK_SECRET` (live-mode values, see [`docs/stripe-setup.md`](docs/stripe-setup.md)).

New migrations run on start, so deploying this release creates the paying tables by itself. A local dev database needs `mix ecto.migrate` after pulling it.

**The bundle replaced the monthly plan (2 Dec 2026, ADR-0005).** The migration `20261202141740_drop_subscriptions` drops the `subscriptions` table: it runs on start in production, and a dev database needs `mix ecto.migrate`. Stripe had never been run, so there was nothing in it to move. Rename `STRIPE_PRICE_MONTHLY` to `STRIPE_PRICE_BUNDLE` wherever it is set (Coolify, a local shell) and give it the id of the bundle's one-time Price, not the old monthly one; without `STRIPE_PRICE_BUNDLE` both buy buttons answer "Payments aren't set up yet."

**A deploy or restart during a research no longer strands it.** A step, site scan, brief or price check cut off by the restart shows as in progress for at most about 36 minutes, until Oban's Lifeline picks its job up: with attempts left it simply runs again (nothing already bought is bought again); at its last attempt it shows as failed within another minute, with "Resume", "Try again" or "Read my site again" to run it again. The numbers and the reasoning are in `ARCHITECTURE.md` (Background work, "Timeouts and orphaned jobs").

**Existing Accounts lose access after this migration.** After `mix ecto.migrate` (dev) or the first deploy with it (prod), every Account that existed before, the owner's included, has no Unpaid Access and no research left, and `/app` sends it to the Billing screen. Mark each one that should keep working with `set_unpaid_access/2` (see Unpaid Access above): `bin/dirmoon rpc 'IO.inspect(Dirmoon.Billing.set_unpaid_access("owner@example.com", true))'` in the production container, `Dirmoon.Billing.set_unpaid_access("owner@example.com", true)` in `iex -S mix` in dev. Only Accounts signed up in dev after the change get Unpaid Access by themselves.

**The old score is gone for good after the results-screen migrations.** Two migrations come with the answer-first results screen: `20261130220307_remove_scores_from_clusters` drops `clusters.score` and `clusters.score_components` (rolling it back restores the columns empty, not the scores; nothing reads them any more, since every topic's go / harder / skip is worked out from stored data when shown), and `20261130221152_rename_score_niches_worker` renames queued step-7 jobs from `Dirmoon.Workers.ScoreNiches` to `Dirmoon.Workers.RecommendNiches`. During the deploy, between the migration and the new container taking over, the old container's topic queries are expected to fail, since they still ask for the dropped columns (inferred from the code, not tested).

After the first deploy: add the site `dirmoon.com` in the Plausible dashboard, or its events are rejected, and create the goals `Sign Up`, `Sign In`, `Pricing`, `Scroll`, `Sample Report`, `How It Works` and `Guides` there, with the custom properties `form`, `place` and `section` (see Analytics above); make `www.dirmoon.com` redirect to `dirmoon.com` in Coolify (two addresses serving the same page count against the site), add the domain to Google Search Console and submit `https://dirmoon.com/sitemap.xml`. `priv/static/robots.txt` and `priv/static/sitemap.xml` hold the domain literally; change them if it changes. The sitemap lists the landing page, the sample report's pages and the guides.

**The sample report** (`/business-validation-report/coffee-roastery-london`; `/business-validation-report` and the older `/sample-report` redirect to it) is a set of ordinary pages: `DirmoonWeb.SampleReportController` renders one template per page from `lib/dirmoon_web/controllers/sample_report_html/` inside the landing layout, with the site's menu (`PageHTML.site_nav/1`). Their content is fixed text and figures, written once on 2026-12-01 from the owner's London coffee roastery research; nothing is read from the database and none of the app's report code is used. Each page's title, description and structured data are in `DirmoonWeb.SampleReportHTML`. To change the sample, edit the templates; `priv/static/sitemap.xml` lists the pages by hand, and a test fails when the two disagree.

**The guides** (`/guides` lists them, `/guides/<name>` is one) are ordinary pages too: `DirmoonWeb.GuideController` renders one template per guide from `lib/dirmoon_web/controllers/guide_html/` inside the landing layout, with the site's menu. Three exist: how to validate a business idea, how to test one, and how to find a profitable niche; they were written on 2026-12-03 for the searches dirmoon's research on itself found (Run 10: "validate business idea", "test a business idea", "how to find a profitable niche"). Their text is fixed; every figure in them is quoted from the sample report inside a "From a real research" box that links to the sample page it came from, and a test fails when a number appears outside such a box. The price of one research at the end of each guide comes from the Billing config. Each guide's title, description, heading and lead are in `DirmoonWeb.GuideHTML`. To add a guide: a template, an entry in `@guides`, and a line in `priv/static/sitemap.xml`.

## Running a real run

1. Set `OPENAI_API_KEY`, `DATAFORSEO_LOGIN` and `DATAFORSEO_PASSWORD`; for an existing site also `PAGESPEED_API_KEY`.
2. Restart the server.
3. Start a research from the new research screen by describing the business.

Each run records its API cost so far; no screen shows it, read it from the console (see API cost under Configuration). Volumes and SERP snapshots fetched in the last 30 days, by any run, are reused instead of bought again. OpenAI or DataForSEO with missing variables keeps answering with demo data in dev, so a run with only one of them set mixes real and demo output. PageSpeed has no demo data: without its key it is simply not configured.

DataForSEO list prices as researched in November 2026. They are unverified estimates; the `cost` field in each API response is what a run records:

| Request | Price |
|---|---|
| Google Ads Live (keywords for keywords, search volume) | $0.09 per request |
| Google Organic SERP Live, top 10 | $0.002 per SERP |
| Google Organic SERP Live with `site:` (the indexed page count) | five times a SERP, $0.01 |
| Labs ranked keywords (where a site ranks) | $0.012 per request plus $0.00012 per phrase returned |
| Business Data, Google My Business Info Live | $0.0054 per request |
| Backlinks (linking sites, all domains of one request together) | $0.024 per request plus $0.000036 per row (rows per domain not confirmed) |
| Minimum top-up | $50 |

Google PageSpeed Insights requests are recorded at no cost. Its price and quota are not stated on the Google pages read so far (unverified); a refused request because of the quota shows on the "Your site" screen as a speed check not done.

## Tests and checks

```sh
mix test                        # all tests
mix test path/to/test.exs:LINE  # one test
mix precommit                   # compile (warnings as errors), unlock unused deps, format, credo, test --cover (threshold in mix.exs)
```

Tests never hit the network: Mox stands in for the external clients and `Req.Test` for their HTTP.

## Docs

- [`docs/design/README.md`](docs/design/README.md): product spec, pipeline, design and open questions
- [`docs/ROADMAP.md`](docs/ROADMAP.md): where dirmoon is today and the stages ahead
- [`CONTEXT.md`](CONTEXT.md): domain language
- [`ARCHITECTURE.md`](ARCHITECTURE.md): how it's built today
- [`docs/adr/`](docs/adr/): architecture decisions
  - [`0001-accounts-with-open-sign-up.md`](docs/adr/0001-accounts-with-open-sign-up.md)
  - [`0002-market-data-is-shared-across-accounts.md`](docs/adr/0002-market-data-is-shared-across-accounts.md)
  - [`0003-user-triggered-steps-queue-and-are-not-retried-by-resume.md`](docs/adr/0003-user-triggered-steps-queue-and-are-not-retried-by-resume.md)
  - [`0004-paid-access-through-allowances.md`](docs/adr/0004-paid-access-through-allowances.md)
  - [`0005-bundle-replaces-the-monthly-plan.md`](docs/adr/0005-bundle-replaces-the-monthly-plan.md)
- [`docs/stripe-setup.md`](docs/stripe-setup.md): the Stripe Dashboard setup for paying
- [`docs/MEMORY.md`](docs/MEMORY.md): decision log
- [`.claude/README.md`](.claude/README.md): the Claude workflow (`/brainstorm` → `/implement` → commit)
