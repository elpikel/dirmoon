defmodule DirmoonWeb.Results.NicheEvidence do
  @moduledoc """
  "Why I say that" under a Niche's decision card, on its own page and in
  the answer view's Start Here: three rows, each a native
  `<details>` whose summary gives a title and a short count, all closed
  until the User or a Price Check opens them (`DirmoonWeb.Results.EvidenceRows`
  keeps which are open, so a re-render keeps them as they are).

    * What people type into Google: the Niche's Reading, the site's page
      when the decision card doesn't show it, the twelve-month trend and the
      table of all its kept Phrases (near-identical ones included), which
      scrolls in its own box on a phone, with the button showing all of them.
    * Who is on Google's first page today: the businesses like yours found
      there by name, the three-part bar with its legend, Google's first page
      of each checked Phrase, each its own `<details>`, and what each Page
      Type means.
    * What competitors charge: the Price Check (start it, its progress, the
      prices found, why it failed) and, for an Existing Site, the page
      comparison (`DirmoonWeb.PageComparison`).

  `phrase_rows/2` shapes the rows of the Phrases table, which the LiveView
  streams.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Format
  alias Dirmoon.PlainFailure
  alias Dirmoon.PriceChecks
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Research.Run
  alias Dirmoon.WebPage.HostName
  alias DirmoonWeb.PageComparison
  alias DirmoonWeb.Results.EvidenceRows
  alias DirmoonWeb.Results.Figures
  alias DirmoonWeb.Results.FirstPageBar
  alias DirmoonWeb.Results.SitePage
  alias DirmoonWeb.Results.TrendLine
  alias DirmoonWeb.ResultsAnswer
  alias DirmoonWeb.RunDisplay

  @phrases_preview 10
  @price_check_failed "I couldn't check the prices."
  @sites_in_row 3
  @competitors_named 3
  @direct_competitor SerpAssessment.direct_competitor()

  @page_type_meanings [
    direct_competitor: "Businesses offering the same as you. The hardest to get ahead of.",
    portal: "Classifieds, city and news sites.",
    directory: "Business listings and comparison sites.",
    blog: "Articles and guides, not offers. A business's page usually beats them.",
    forum: "Forums and question-and-answer sites. A business's page usually beats them."
  ]
  @phrase_forms %{one: "search", other: "searches"}
  @no_holders_text Dirmoon.Competition.holders([])
  @review_forms %{one: "review", other: "reviews"}
  @result_forms %{one: "result", other: "results"}
  @quick_win_forms %{one: "quick win", other: "quick wins"}
  @page_forms %{one: "page", other: "pages"}
  @read_forms %{one: "page read", other: "pages read"}

  @doc """
  The rows of the Niche's Phrases tables from its detail
  (`Dirmoon.Niches.niche_detail/3`): every Phrase whose first page was
  read (`checked?: true`), then the first ten of the others, or all of
  them with `all?: true`. A checked row names the first three sites on the
  Phrase's first page and how many more there are, or says Google showed
  no results.
  """
  def phrase_rows(%{phrases: phrases, first_pages: first_pages}, %{all?: all?}) do
    results_by_phrase = Map.new(first_pages, &{&1.id, &1.results})
    {checked, other} = Enum.split_with(phrases, & &1.checked?)
    shown = if all?, do: checked ++ other, else: checked ++ Enum.take(other, @phrases_preview)

    Enum.map(shown, &phrase_row(&1, Map.get(results_by_phrase, &1.id, [])))
  end

  attr :id, :string, required: true

  @doc "The pill marking a Phrase as a Quick Win."
  def quick_win_pill(assigns) do
    ~H"""
    <span
      id={@id}
      data-part="quick-win"
      class="rounded-pill border border-app-good px-[7px] py-px font-mono text-[10px] leading-4 whitespace-nowrap text-app-good"
    >
      quick win
    </span>
    """
  end

  attr :run, Run, required: true
  attr :summary, :map, required: true, doc: "the Niche's summary (`Dirmoon.Niches.list_summaries/1`)"
  attr :detail, :map, required: true, doc: "`Dirmoon.Niches.niche_detail/3`"
  attr :niche_phrases, :any, required: true, doc: "the stream of the checked rows of `phrase_rows/2`"
  attr :other_niche_phrases, :any, required: true, doc: "the stream of its other rows"
  attr :show_all_niche_phrases, :boolean, required: true
  attr :price_check, PriceCheck, default: nil
  attr :competitor_page_count, :integer, required: true
  attr :page_comparison, :map, default: nil
  attr :site_page, :any, required: true, doc: "the site's page for the Niche to show here, :unknown to show none"
  attr :rows, :map, required: true, doc: "which parts are open (`DirmoonWeb.Results.EvidenceRows`)"

  attr :explain_first_page?, :boolean,
    default: false,
    doc: "whether the first-pages row's title is the page's first mention of Google's first page"

  @doc "The three rows of evidence, each closed until opened."
  def evidence(assigns) do
    %{detail: %{phrases: phrases} = detail} = assigns
    phrase_total = length(phrases)
    checked_count = Enum.count(phrases, & &1.checked?)

    assigns =
      assign(assigns,
        phrase_total: phrase_total,
        phrase_noun: Format.plural(phrase_total, @phrase_forms),
        preview_size: @phrases_preview,
        checked_count: checked_count,
        other_count: phrase_total - checked_count,
        checked_note: checked_note(%{checked: checked_count, total: phrase_total, share: Map.get(detail, :checked_share)})
      )

    ~H"""
    <section
      id="niche-evidence"
      phx-hook=".ScrollIntoView"
      class="mt-6 flex flex-col gap-2"
    >
      <h2 class="m-0 text-sm font-semibold text-on-app-2">Why I say that</h2>

      <.row
        id="niche-evidence-phrases"
        row={:phrases}
        rows={@rows}
        title="What people type into Google"
      >
        <:count>
          {@phrase_total} {@phrase_noun}<span
            :if={@detail.quick_win_count > 0}
            id="niche-quick-win-count"
          > · {@detail.quick_win_count} {Format.plural(@detail.quick_win_count, quick_win_forms())}</span>
        </:count>
        <p
          :if={@summary.niche.reading}
          id="niche-reading"
          class="m-0 text-[15px] leading-[1.55] text-on-app-2"
        >
          {@summary.niche.reading}
        </p>
        <SitePage.line
          id="niche-site-page"
          site_page={@site_page}
          linked
          class="text-sm leading-normal"
        />
        <TrendLine.line id="niche-trend" trend={@detail.trend} />
        <p :if={@phrase_total == 0} id="niche-phrases-none" class="m-0 text-sm text-on-app-muted">
          No search is left here.
        </p>
        <p
          :if={@checked_count > 0}
          id="niche-phrases-checked-note"
          class="m-0 text-sm leading-normal text-on-app-2"
        >
          {@checked_note}
        </p>
        <.phrases_table
          :if={@checked_count > 0}
          id="niche-phrases"
          run={@run}
          rows={@niche_phrases}
          first_page_column?
        />
        <h3
          :if={@checked_count > 0 and @other_count > 0}
          id="niche-phrases-other-heading"
          class="m-0 text-sm font-semibold text-on-app-2"
        >
          Typed less often
        </h3>
        <.phrases_table
          :if={@other_count > 0}
          id="niche-other-phrases"
          run={@run}
          rows={@other_niche_phrases}
          first_page_column?={false}
        />
        <.button
          :if={@other_count > @preview_size and not @show_all_niche_phrases}
          id="all-phrases"
          variant="outline"
          size="large"
          phx-click="show_all_niche_phrases"
          class="self-start"
        >
          All {@phrase_total} {@phrase_noun}
        </.button>
      </.row>

      <.row
        id="niche-evidence-first-pages"
        row={:first_pages}
        rows={@rows}
        title={first_pages_title(@explain_first_page?)}
      >
        <:count>{first_pages_count(@summary.first_page)}</:count>
        <p
          :if={is_nil(@summary.first_page)}
          id="first-pages-unchecked"
          class="m-0 text-sm leading-normal text-on-app-2"
        >
          I haven't checked who is on Google's first page for these searches.
        </p>
        <.first_pages
          :if={@summary.first_page}
          run={@run}
          counts={@summary.first_page}
          first_pages={@detail.first_pages}
          rows={@rows}
        />
      </.row>

      <.row
        id="niche-evidence-prices"
        row={:prices}
        rows={@rows}
        title="What competitors charge"
      >
        <:count>{prices_count(@price_check, @competitor_page_count)}</:count>
        <.competitor_prices
          price_check={@price_check}
          competitor_page_count={@competitor_page_count}
          existing_site?={@run.mode == :existing_site}
        />
        <PageComparison.table :if={@page_comparison} comparison={@page_comparison} />
      </.row>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".ScrollIntoView">
        export default {
          mounted() {
            this.handleEvent("niche-evidence:scroll", ({id}) => {
              const target = document.getElementById(id)
              if (target) target.scrollIntoView({behavior: "smooth", block: "start"})
            })
          }
        }
      </script>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :row, :any, required: true, doc: "the part this row is in `DirmoonWeb.Results.EvidenceRows`"
  attr :rows, :map, required: true
  attr :title, :string, required: true
  slot :count, required: true
  slot :inner_block, required: true

  defp row(assigns) do
    ~H"""
    <details
      id={@id}
      open={EvidenceRows.open?(@rows, @row)}
      class="group/evidence min-w-0 rounded-tile border border-app-line bg-app-raised"
    >
      <summary
        phx-click="toggle_evidence"
        phx-value-row={EvidenceRows.param(@row)}
        class="flex min-h-target-min cursor-pointer list-none flex-wrap items-center gap-x-3 gap-y-0.5 px-[18px] py-3 [&::-webkit-details-marker]:hidden"
      >
        <span class="min-w-0 flex-[1_1_200px] text-[15px] font-semibold text-on-app">{@title}</span>
        <span class="flex items-center gap-2 text-[13px] text-on-app-muted">
          <span data-part="count">{render_slot(@count)}</span>
          <.icon
            name="hero-chevron-down-mini"
            class="size-5 flex-none transition-transform duration-150 group-open/evidence:rotate-180"
          />
        </span>
      </summary>
      <div class="flex min-w-0 flex-col gap-4 border-t border-app-line px-[18px] py-4 max-sm:px-3.5">
        {render_slot(@inner_block)}
      </div>
    </details>
    """
  end

  attr :id, :string, required: true
  attr :run, Run, required: true
  attr :rows, :any, required: true, doc: "a stream of rows"
  attr :first_page_column?, :boolean, required: true

  defp phrases_table(assigns) do
    ~H"""
    <div class="overflow-x-auto rounded-tile border border-app-line-strong bg-app-raised">
      <table class={[
        "w-full border-collapse text-sm",
        if(@first_page_column?, do: "max-[859px]:min-w-[560px]", else: "max-[859px]:min-w-[400px]")
      ]}>
        <thead class="text-left font-mono text-[10px] uppercase tracking-[0.08em] text-on-app-muted">
          <tr>
            <th
              scope="col"
              rowspan="2"
              class="border-b border-app-line-strong px-4 py-3 align-bottom font-medium"
            >
              Search
            </th>
            <th
              id={"#{@id}-volumes"}
              scope="colgroup"
              colspan={if(@run.city, do: 2, else: 1)}
              class="px-2.5 pt-3 pb-1 text-right font-medium normal-case tracking-normal"
            >
              How many times a month people type it
            </th>
            <th
              scope="col"
              rowspan="2"
              class="border-b border-app-line-strong px-2.5 py-3 text-right align-bottom font-medium"
            >
              Ad click price
            </th>
            <th
              :if={@first_page_column?}
              scope="col"
              rowspan="2"
              class="border-b border-app-line-strong px-4 py-3 align-bottom font-medium"
            >
              Who is on Google's first page
            </th>
            <th
              :if={@run.mode == :existing_site}
              id={"#{@id}-position"}
              scope="col"
              rowspan="2"
              class="border-b border-app-line-strong px-4 py-3 text-right align-bottom font-medium"
            >
              Your position
            </th>
          </tr>
          <tr>
            <th
              id={"#{@id}-country"}
              scope="col"
              class="border-b border-app-line-strong px-2.5 pb-3 text-right font-medium"
            >
              {if Run.whole_world?(@run), do: "Worldwide", else: @run.country_name}
            </th>
            <th
              :if={@run.city}
              id={"#{@id}-city"}
              scope="col"
              class="border-b border-app-line-strong px-2.5 pb-3 text-right font-medium"
            >
              {@run.city}
            </th>
          </tr>
        </thead>
        <tbody id={@id} phx-update="stream">
          <tr :for={{dom_id, row} <- @rows} id={dom_id}>
            <td class="border-t border-app-line-strong px-4 py-3 font-medium">{row.phrase}</td>
            <td class="border-t border-app-line-strong px-2.5 py-3 text-right font-mono">
              {row.volume}
            </td>
            <td
              :if={@run.city}
              class="border-t border-app-line-strong px-2.5 py-3 text-right font-mono text-on-app-2"
            >
              {row.city_volume}
            </td>
            <td class="border-t border-app-line-strong px-2.5 py-3 text-right font-mono whitespace-nowrap">
              {row.cpc}
            </td>
            <td
              :if={@first_page_column?}
              class="border-t border-app-line-strong px-4 py-3 break-words text-on-app-2"
            >
              <span :if={row.sites == []}>{row.holders}</span>
              <span :if={row.sites != []} class="flex flex-col gap-0.5">
                <span data-part="sites" class="text-on-app">{Enum.join(row.sites, ", ")}</span>
                <span class="text-xs text-on-app-muted">
                  {row.holders}<a
                    :if={row.more_sites > 0}
                    data-part="more-sites"
                    href={"#first-page-#{row.id}"}
                    phx-click="open_first_page"
                    phx-value-id={row.id}
                    class="ml-1.5 text-on-app-2 underline decoration-app-line-strong underline-offset-2 hover:decoration-accent"
                  >and {row.more_sites} more</a>
                </span>
              </span>
            </td>
            <td
              :if={@run.mode == :existing_site}
              class="border-t border-app-line-strong px-4 py-3 text-right font-mono whitespace-nowrap"
            >
              <span class="inline-flex items-center justify-end gap-2">
                <.quick_win_pill :if={row.quick_win?} id={"#{dom_id}-quick-win"} />{row.position}
              </span>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr :run, Run, required: true
  attr :counts, :map, required: true, doc: "the summary's first-page counts"
  attr :first_pages, :list, required: true
  attr :rows, :map, required: true

  defp first_pages(assigns) do
    assigns =
      assign(assigns,
        competitors: competitors_sentence(assigns.first_pages),
        map_note: map_note(assigns.first_pages)
      )

    ~H"""
    <p id="niche-competitors" class="m-0 text-[15px] leading-normal break-words text-on-app-2">
      {@competitors}
    </p>
    <p
      :if={@map_note}
      id="niche-map-note"
      class="m-0 flex items-start gap-2 text-[15px] leading-normal break-words text-on-app-2"
    >
      <.icon name="hero-map-pin" class="mt-0.5 size-5 flex-none text-on-app-muted" />
      <span>{@map_note}</span>
    </p>
    <p
      :if={RunDisplay.whole_world_note(@run)}
      id="niche-world-note"
      class="m-0 text-[13px] leading-normal text-on-app-2"
    >
      {RunDisplay.whole_world_note(@run)}
    </p>
    <div :if={@counts.total > 0} class="flex flex-col gap-3">
      <FirstPageBar.bar id="niche-first-page" counts={@counts} />
      <FirstPageBar.legend id="niche-first-page-legend" />
    </div>
    <div id="first-pages" class="flex flex-col gap-2">
      <details
        :for={first_page <- @first_pages}
        id={"first-page-#{first_page.id}"}
        open={EvidenceRows.open?(@rows, {:first_page, first_page.id})}
        class="group/first-page min-w-0 rounded-tile border border-app-line-strong bg-app-raised"
      >
        <summary
          phx-click="toggle_evidence"
          phx-value-row={EvidenceRows.param({:first_page, first_page.id})}
          class="flex min-h-target-min cursor-pointer list-none items-center justify-between gap-3 px-4 py-2 text-sm font-medium [&::-webkit-details-marker]:hidden"
        >
          <span class="flex min-w-0 flex-wrap items-baseline gap-x-2 break-words">
            <span data-part="first-page-label" class="text-xs font-normal text-on-app-muted">
              When someone types into Google:
            </span>
            <span data-part="first-page-phrase">“{first_page.phrase}”</span>
          </span>
          <span class="flex flex-none items-center gap-2 font-mono text-[11px] text-on-app-muted">
            {result_count(first_page.results)}
            <.icon
              name="hero-chevron-down-mini"
              class="size-4 flex-none transition-transform duration-150 group-open/first-page:rotate-180"
            />
          </span>
        </summary>
        <p
          :if={first_page.results == []}
          class="m-0 border-t border-app-line-strong px-4 py-3 text-sm text-on-app-muted"
        >
          Google showed no results for this search.
        </p>
        <div
          :if={first_page.map != []}
          data-part="first-page-map"
          class="flex flex-col gap-1.5 border-t border-app-line-strong px-4 py-3 text-sm"
        >
          <span class="flex items-center gap-1.5 text-xs text-on-app-muted">
            <.icon name="hero-map-pin-mini" class="size-4 flex-none" />
            On Google's map for this search
          </span>
          <ul class="m-0 flex list-none flex-col gap-1 p-0">
            <li
              :for={business <- first_page.map}
              data-part="map-business"
              class="flex flex-wrap items-baseline gap-x-2 break-words"
            >
              <span class="font-medium">{business.name}</span>
              <span :if={map_rating(business)} class="font-mono text-[11px] text-on-app-muted">
                {map_rating(business)}
              </span>
            </li>
          </ul>
        </div>
        <ol class="m-0 flex list-none flex-col p-0">
          <li
            :for={result <- first_page.results}
            data-part="first-page-result"
            class="flex flex-wrap items-baseline gap-x-3 gap-y-0.5 border-t border-app-line-strong px-4 py-2.5 text-sm"
          >
            <span class="w-5 shrink-0 font-mono text-[11px] text-on-app-muted">{result.position}</span>
            <span class="flex min-w-0 flex-[1_1_220px] flex-col gap-0.5">
              <.link
                :if={web_url?(result.url)}
                href={result.url}
                target="_blank"
                rel="noopener noreferrer nofollow"
                class="font-medium break-all text-on-app underline decoration-app-line-strong underline-offset-2 transition-colors duration-150 hover:decoration-accent"
              >
                {HostName.to_unicode(result.domain)}
              </.link>
              <span :if={not web_url?(result.url)} class="font-medium break-all">{HostName.to_unicode(
                result.domain
              )}</span>
              <span :if={result.title} class="text-xs break-words text-on-app-muted">{result.title}</span>
            </span>
            <span :if={result.page_type_name} data-part="page-type" class="text-xs text-on-app-2">
              {result.page_type_name}
            </span>
          </li>
        </ol>
      </details>
    </div>
    <dl
      id="page-type-legend"
      class="m-0 grid grid-cols-[repeat(auto-fit,minmax(min(220px,100%),1fr))] gap-x-5 gap-y-2 text-xs leading-normal"
    >
      <div
        :for={entry <- page_type_legend(@first_pages)}
        id={"page-type-#{entry.page_type}"}
        class="flex flex-col gap-0.5"
      >
        <dt class="font-medium text-on-app-2">{entry.name}</dt>
        <dd class="m-0 text-on-app-muted">{entry.meaning}</dd>
        <dd :if={entry.sites != []} data-part="sites" class="m-0 mt-1 flex flex-col gap-0.5">
          <span :for={site <- entry.sites} data-part="site" class="break-all text-on-app-2">
            <.link
              :if={web_url?(site.url)}
              href={site.url}
              target="_blank"
              rel="noopener noreferrer nofollow"
              class="text-on-app underline decoration-app-line-strong underline-offset-2 transition-colors duration-150 hover:decoration-accent"
            >
              {HostName.to_unicode(site.domain)}
            </.link>
            <span :if={not web_url?(site.url)}>{HostName.to_unicode(site.domain)}</span>
            <span :if={site.count > 1} class="font-mono text-[11px] text-on-app-muted">
              ×{site.count}
            </span>
          </span>
        </dd>
      </div>
    </dl>
    """
  end

  attr :price_check, PriceCheck, default: nil
  attr :competitor_page_count, :integer, required: true
  attr :existing_site?, :boolean, required: true

  defp competitor_prices(assigns) do
    ~H"""
    <div id="competitor-prices" class="flex flex-col gap-2.5">
      <p
        :if={is_nil(@price_check) and @competitor_page_count == 0}
        id="competitor-prices-none"
        class="m-0 text-sm leading-normal text-on-app-muted"
      >
        No business like yours is on Google's first page for these searches, so I have no prices to check.
      </p>
      <p
        :if={@price_check && @price_check.status == :failed}
        id="competitor-prices-error"
        class="m-0 text-sm leading-normal text-app-warn"
      >
        {price_check_failure_line(@price_check)}
      </p>
      <div
        :if={startable?(@price_check, @competitor_page_count)}
        class="flex flex-col items-start gap-2.5"
      >
        <p id="check-prices-note" class="m-0 text-sm leading-normal text-on-app-muted">
          {check_prices_note(@existing_site?)}
        </p>
        <.button
          id="check-prices"
          variant="outline"
          size="large"
          phx-click="check_prices"
          phx-disable-with="Starting…"
        >
          {if(@existing_site?,
            do: "Check competitor prices and pages",
            else: "Check competitor prices"
          )}
        </.button>
      </div>
      <p
        :if={@price_check && @price_check.status == :checking}
        id="competitor-prices-status"
        role="status"
        class="m-0 text-sm leading-normal text-on-app-2"
      >
        I'm reading competitor pages and looking for prices: {pages_read_line(@price_check)} done.
      </p>
      <p
        :if={@price_check && @price_check.status == :done}
        id="competitor-prices-source"
        class="m-0 text-xs leading-normal text-on-app-muted"
      >
        I copy prices exactly as the pages write them. I checked each one against the page text.
      </p>
      <ul
        :if={@price_check && @price_check.status == :done}
        id="competitor-prices-list"
        class="m-0 flex list-none flex-col p-0 rounded-tile border border-app-line-strong bg-app-raised"
      >
        <li
          :for={page <- @price_check.competitor_pages}
          id={"competitor-page-#{page.id}"}
          data-outcome={page.outcome}
          class="flex flex-col gap-1 border-t border-app-line-strong px-4 py-3 text-sm first:border-t-0"
        >
          <.link
            :if={web_url?(page.read_url || page.url)}
            href={page.read_url || page.url}
            target="_blank"
            rel="noopener noreferrer"
            data-part="domain"
            class="font-medium break-all text-on-app underline decoration-app-line-strong underline-offset-2 transition-colors duration-150 hover:decoration-accent"
          >
            {HostName.to_unicode(page.domain)}
          </.link>
          <span
            :if={not web_url?(page.read_url || page.url)}
            data-part="domain"
            class="font-medium break-all"
          >
            {HostName.to_unicode(page.domain)}
          </span>
          <ul :if={page.outcome == :prices_found} class="m-0 flex list-none flex-col gap-0.5 p-0">
            <li :for={offer <- page.offers} data-part="offer" class="break-words text-on-app-2">
              {offer.name}: <span class="font-mono whitespace-nowrap text-on-app">{offer.price}</span>
            </li>
          </ul>
          <span :if={page.outcome == :no_prices} data-part="no-prices" class="text-on-app-muted">
            I found no prices on this page
          </span>
          <span :if={page.outcome == :unreadable} data-part="unreadable" class="text-on-app-muted">
            This page could not be opened
          </span>
        </li>
      </ul>
    </div>
    """
  end

  defp phrase_row(phrase, first_page_results) do
    domains = Enum.map(first_page_results, & &1.domain)

    %{
      sites: Enum.take(domains, @sites_in_row),
      more_sites: max(length(domains) - @sites_in_row, 0),
      id: phrase.id,
      phrase: phrase.phrase,
      checked?: phrase.checked?,
      volume: Figures.volume(phrase.volume),
      city_volume: Figures.volume(phrase.city_volume),
      cpc: Figures.click_price(phrase.cpc, phrase.currency),
      holders: holders_words(phrase),
      position: Figures.position(phrase.current_position),
      quick_win?: phrase.quick_win?
    }
  end

  defp quick_win_forms, do: @quick_win_forms

  defp holders_words(%{checked?: true, holders: holders}) when holders == @no_holders_text, do: "Google showed no results"
  defp holders_words(%{holders: holders}), do: holders

  defp checked_note(%{checked: total, total: total}),
    do:
      "I read the first 10 results Google shows for #{Format.plural(total, %{one: "this search", other: "each of these searches"})}."

  defp checked_note(%{checked: checked} = counts) do
    "I read the first 10 results Google shows for " <>
      "#{if(checked == 1, do: "the search", else: "the #{Format.integer(checked)} searches")} people type most." <>
      share_sentence(counts)
  end

  defp share_sentence(%{share: nil}), do: ""
  defp share_sentence(%{checked: 1, share: share}), do: " That's #{share}% of how often people search for this."
  defp share_sentence(%{share: share}), do: " Together they make up #{share}% of how often people search for this."

  defp first_pages_title(explain?) do
    title = "Who is on Google's first page today"
    if explain?, do: RunDisplay.explain_first_page(title), else: title
  end

  defp first_pages_count(nil), do: "not checked"
  defp first_pages_count(%{total: total}), do: "#{Format.integer(total)} #{Format.plural(total, @result_forms)}"

  defp prices_count(nil, 0), do: "nobody to check"
  defp prices_count(nil, _competitor_page_count), do: "not checked yet"
  defp prices_count(%PriceCheck{status: :checking}, _competitor_page_count), do: "checking…"
  defp prices_count(%PriceCheck{status: :failed}, _competitor_page_count), do: "couldn't check"

  defp prices_count(%PriceCheck{status: :done, competitor_pages: pages}, _competitor_page_count),
    do: "#{length(pages)} #{Format.plural(length(pages), @read_forms)}"

  defp competitors_sentence(first_pages) do
    first_pages
    |> Enum.flat_map(& &1.results)
    |> Enum.filter(&(&1.page_type == @direct_competitor))
    |> Enum.frequencies_by(& &1.domain)
    |> Enum.sort_by(fn {domain, count} -> {-count, domain} end)
    |> Enum.map(fn {domain, _count} -> HostName.to_unicode(domain) end)
    |> named_competitors()
  end

  defp named_competitors([]), do: "No business like yours is on it."
  defp named_competitors([only]), do: "The one business like yours on it: #{only}."

  defp named_competitors(names) when length(names) <= @competitors_named do
    {last, first_ones} = List.pop_at(names, -1)
    "The businesses like yours on it: #{Enum.join(first_ones, ", ")} and #{last}."
  end

  defp named_competitors(names) do
    {named, more} = Enum.split(names, @competitors_named)
    "The businesses like yours on it: #{Enum.join(named, ", ")} and #{length(more)} more."
  end

  # Google's map of local businesses sits apart from the ten results, and a
  # web page alone doesn't get a business onto it.
  defp map_note(first_pages) do
    case Enum.count(first_pages, &(&1.map != [])) do
      0 ->
        nil

      with_map ->
        "#{ResultsAnswer.map_scope(length(first_pages), with_map)}, Google also shows a map of local businesses. To be on it you need a free Google Business Profile, " <>
          "and reviews on it; a web page alone isn't enough."
    end
  end

  defp map_rating(%{rating: rating, reviews: reviews}) when is_number(rating) and is_integer(reviews),
    do: "rated #{rating} · #{Format.integer(reviews)} #{Format.plural(reviews, @review_forms)}"

  defp map_rating(_no_rating), do: nil

  defp result_count(results), do: "#{length(results)} #{Format.plural(length(results), @result_forms)}"

  defp check_prices_note(existing_site?) do
    "I'll open the pages of up to #{PriceChecks.page_limit()} businesses like yours from Google's first page" <>
      check_prices_work(existing_site?) <> "."
  end

  defp check_prices_work(false), do: " and copy the prices they state"
  defp check_prices_work(true), do: ", copy the prices they state and compare their pages with yours"

  defp price_check_failure_line(%PriceCheck{error: error}) do
    case PlainFailure.cause(error) do
      nil -> @price_check_failed
      cause -> "#{@price_check_failed} #{cause}"
    end
  end

  defp startable?(nil, competitor_page_count), do: competitor_page_count > 0
  defp startable?(%PriceCheck{status: status}, _competitor_page_count), do: status == :failed

  defp pages_read_line(%PriceCheck{competitor_pages: pages}) do
    read = Enum.count(pages, &(&1.outcome != :waiting))
    "#{read} of #{length(pages)} #{Format.plural(length(pages), @page_forms)}"
  end

  defp web_url?("http://" <> _rest), do: true
  defp web_url?("https://" <> _rest), do: true
  defp web_url?(_other), do: false

  defp page_type_legend(first_pages) do
    plurals = SerpAssessment.page_type_plurals()
    results_by_page_type = first_pages |> Enum.flat_map(& &1.results) |> Enum.group_by(& &1.page_type)

    Enum.map(@page_type_meanings, fn {page_type, meaning} ->
      %{
        page_type: page_type,
        name: Map.fetch!(plurals, page_type),
        meaning: meaning,
        sites: results_by_page_type |> Map.get(page_type, []) |> sites()
      }
    end)
  end

  defp sites(results) do
    results
    |> Enum.group_by(& &1.domain)
    |> Enum.map(fn {domain, [first | _rest] = of_domain} ->
      %{domain: domain, url: first.url, count: length(of_domain)}
    end)
    |> Enum.sort_by(&{-&1.count, &1.domain})
  end
end
