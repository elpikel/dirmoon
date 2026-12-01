# dirmoon

@AGENTS.md

Turns a plain-language business description into a ranked list of search niches worth going after (which to go for, which are harder, which to skip), to validate a business idea. The brief (page plan) feature is gone from the app; its code stays, unreachable. Overview: `README.md`. Product spec and design handover: `docs/design/README.md`. Domain language: `CONTEXT.md`. Architecture: `ARCHITECTURE.md`.

## Commands

- `mix setup` - install deps, create and migrate the DB, build assets
- `mix phx.server` - run the app at http://localhost:4000
- `mix test` - run all tests
- `mix test path/to/test.exs:LINE` - run one test
- `mix precommit` - compile with warnings as errors, unlock unused deps, format, credo, test with coverage (fails below the `test_coverage` threshold in `mix.exs`)

## Product rules

These come from `docs/design/README.md`; read it before building a pipeline step or a screen.

- **Open questions are the owner's.** Section 9 of the handover lists what isn't decided (LLM provider, Pagedock deploy interface, the name itself…). Ask, don't guess.
- **The LLM never invents final phrases.** It writes Seeds and filters, groups and writes content; Phrases come from the keyword API.
- **Never re-buy data.** Every step's output and every raw API response is stored (`jsonb` next to the parsed rows); resuming a run or changing a prompt reuses what's stored. Deliberate exceptions: web pages dirmoon reads keep their Page Facts (and a competitor page its text), never the HTML, and a PageSpeed answer is kept without its screenshots.
- **Every run records its API cost; no screen shows it.**
- **Pages contain no invented price, phone, address or factual claim.** A missing value stays a visible `[PLACEHOLDER]`.
- **Numbers in the reference designs are invented.** Never copy them into seeds, fixtures presented as real, or copy.
- **UI:** interface copy is English, because the audience is global; market-facing content (Seeds, Phrases, the Brief and the Page) is in the run's market language; colours only from `assets/css/tokens.css` (handover tokens plus the app surface tokens); every screen works at 390 px wide.
- **Accounts with open sign-up, paid research** (ADR-0001, ADR-0004): anyone can sign up and each User's data belongs to their Account; every research is paid for through Stripe, a single research or a monthly plan at the configured prices, except in an Account marked Unpaid Access; still no onboarding flow in the app, though a User who agrees at sign-up gets two emails about using dirmoon.
- **The offer lives in config.** Prices and the numbers of researches, briefs and price checks come from `config :dirmoon, Dirmoon.Billing` (`Billing.offer/0`); never write them into templates or tests.

## Agent skills

### Work tracking

No issue tracker: tasks are local, with plans and working docs in `.claude/work/<slug>/` (git-ignored). Flow: `/brainstorm` → review → `/implement` (uncommitted, may run on `main`) → review → "yes, commit". See `.claude/README.md`; repo settings in `.claude/project.md`.

### Domain docs

Single-context layout: one `CONTEXT.md` + `docs/adr/` at the repo root.
