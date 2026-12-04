# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# `new_accounts_unpaid` gives every new Account Unpaid Access (on in dev, and in prod while payments are off).
config :dirmoon, Dirmoon.Accounts, new_accounts_unpaid: false

# What dirmoon offers (prices in USD, as shown; the amounts charged live in Stripe's Prices): a
# Single Research, valid `single_valid_months` from the day it is paid, and a Bundle of
# `bundle_researches` paid once, valid `bundle_valid_months` from the day it is paid (ADR-0005).
# Then the Research Caps.
config :dirmoon, Dirmoon.Billing,
  single_price: "10",
  single_valid_months: 6,
  bundle_price: "49",
  bundle_researches: 10,
  bundle_valid_months: 6,
  briefs_per_research: 3,
  price_checks_per_research: 3

# Stripe (ADR-0004). `api_version` pins Stripe's API, the webhook endpoint must use the same one.
# `automatic_tax` turns on Stripe Tax in Checkout (set it up in Stripe first). The secret key and
# the two Price ids come from the environment (config/runtime.exs).
config :dirmoon, Dirmoon.Billing.Stripe.HTTP,
  base_url: "https://api.stripe.com",
  api_version: "2026-11-18.endive",
  automatic_tax: false,
  req_options: []

# Recommendation cut-offs (and the click price bands of `Dirmoon.Niches.ClickValue`, in USD): monthly searches below `skip_below` make a Niche Skip; `many_from` is where the
# Answer says people search for the idea. The `city_` ones apply to a run judged on its city; a whole-world
# run is judged with the country ones (there are no separate worldwide cut-offs).
# Sites so big that a business's own page rarely gets ahead of them on
# Google, whatever kind of page they show: national directories and review
# sites, marketplaces, social networks, the largest forums and reference
# sites. Step 5 counts a first-page result from one of them as a big portal,
# never as a directory, forum or blog that is easy to beat. A name ending in
# ".*" is that site under any country ending (amazon.com, amazon.co.uk).
config :dirmoon, Dirmoon.Competition, big_sites: ~w(
    yelp.* tripadvisor.* trustpilot.com yellowpages.com bbb.org angi.com thumbtack.com homeadvisor.com
    houzz.* nextdoor.com foursquare.com groupon.* booking.com expedia.* airbnb.* zillow.com indeed.*
    glassdoor.* amazon.* ebay.* etsy.com walmart.com target.com aliexpress.com allegro.pl olx.* craigslist.org
    reddit.com quora.com facebook.com instagram.com youtube.com tiktok.com pinterest.* linkedin.com x.com
    twitter.com wikipedia.org google.* apple.com medium.com
  )
config :dirmoon, Dirmoon.DataForSEO.HTTP, base_url: "https://api.dataforseo.com", req_options: []

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
# `prices` are USD per million tokens, from OpenAI's pricing page (November 2026).
# A model missing here is refused, so a run never records an LLM call at no cost.
config :dirmoon, Dirmoon.LLM.OpenAI,
  base_url: "https://api.openai.com",
  model: "gpt-6.2-sol",
  req_options: [],
  prices: %{
    "gpt-6.2-astra" => %{input: "8.00", cached_input: "0.40", output: "40.00"},
    "gpt-6.2-sol" => %{input: "2.00", cached_input: "0.10", output: "10.00"},
    "gpt-6.1-terra" => %{input: "1.00", cached_input: "0.05", output: "5.00"},
    "gpt-6-luna" => %{input: "0.10", cached_input: "0.01", output: "0.50"}
  }

config :dirmoon, Dirmoon.Mailer, adapter: Swoosh.Adapters.Local

# A research with no country (the whole world) counts searches worldwide, but Google has no worldwide first
# page: its first pages are read as seen from this country (an ISO code from the stored country list).
config :dirmoon, Dirmoon.Markets, first_page_country_for_world: "US"

config :dirmoon, Dirmoon.Niches,
  skip_below: 100,
  city_skip_below: 10,
  many_from: 10_000,
  city_many_from: 1_000,
  click_price_little_from: "0.50",
  click_price_worth_from: "2.00"

config :dirmoon, Dirmoon.PageSpeed.HTTP, base_url: "https://www.googleapis.com", req_options: []
config :dirmoon, Dirmoon.Repo, types: Dirmoon.Repo.PostgrexTypes
config :dirmoon, Dirmoon.WebPage.HTTP, req_options: []
# Plausible Analytics, proxied through dirmoon's own domain. The host is set in prod.exs only.
config :dirmoon, DirmoonWeb.AnalyticsController, plausible_host: nil, req_options: []

# Configure the endpoint
config :dirmoon, DirmoonWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: DirmoonWeb.ErrorHTML, json: DirmoonWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Dirmoon.PubSub,
  live_view: [signing_salt: "kElU6Rxm"]

config :dirmoon, Oban,
  engine: Oban.Engines.Basic,
  repo: Dirmoon.Repo,
  queues: [pipeline: 5, site_scan: 2, mail: 2, maintenance: 1],
  plugins: [Oban.Plugins.Pruner],
  # A job a restart or deploy left `executing` runs again (or, at its last
  # attempt, is discarded and its work failed by FailOrphanedWork). Must stay
  # above every worker's `timeout/1` (30 minutes at most), so a job still at
  # work is never rescued.
  lifeline: [rescue_after: {35, :minutes}],
  cron: [crontab: [{"* * * * *", Dirmoon.Workers.FailOrphanedWork}]]

# The address sign-in emails are sent from. Production reads MAIL_FROM (config/runtime.exs).
config :dirmoon, :mail_from, "contact@example.com"

config :dirmoon, :scopes,
  user: [
    default: true,
    module: Dirmoon.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:account, :id],
    schema_key: :account_id,
    schema_type: :id,
    schema_table: :accounts,
    test_setup_helper: :sign_up_and_log_in_user
  ]

config :dirmoon,
  ecto_repos: [Dirmoon.Repo],
  llm_adapter: Dirmoon.LLM.NotConfigured,
  data_for_seo_adapter: Dirmoon.DataForSEO.NotConfigured,
  page_speed_adapter: Dirmoon.PageSpeed.NotConfigured,
  stripe_adapter: Dirmoon.Billing.Stripe.NotConfigured,
  web_page_adapter: Dirmoon.WebPage.HTTP,
  price_check_page_limit: 5,
  site_scan_page_limit: 50,
  site_scan_stale_after_minutes: 15,
  grouping_phrase_limit: 400,
  serp_phrase_limit: 30,
  ranked_phrases_limit: 1000,
  serp_max_age_days: 30,
  market_lists_max_age_days: 30,
  generators: [timestamp_type: :utc_datetime]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  dirmoon: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :filter_parameters, ["password", "code"]
config :phoenix, :json_library, Jason

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  dirmoon: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
