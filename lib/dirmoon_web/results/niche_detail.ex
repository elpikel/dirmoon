defmodule DirmoonWeb.Results.NicheDetail do
  @moduledoc """
  One Niche presented to decide on, the same wherever the results screen
  shows it: as the answer view's Start Here and as the Niche opened on its
  own (`&niche=<id>`). `detail/1` is the decision card (with the prompt box's lime bottom
  edge when it is a Go Start Here under the answer's heading), with the label of its
  Recommendation (left out under the Start Here heading when the heading says
  it already), its name as a heading (the h1 on the Niche's own page, an
  h2 under the answer's headline), one verdict sentence
  (`DirmoonWeb.NicheAdvice.verdict/2`) and up to three facts, with no
  action; then "Why I say that", the evidence in three closed rows
  (`DirmoonWeb.Results.NicheEvidence`). `opened/1` frames it as the Niche's
  own page: a breadcrumb before it, the view the page sits under as a link,
  then the Niche's name as the current page.

  The facts are how many people search for it, how many results on
  Google's first page are businesses like yours (or that it wasn't
  checked), and the most useful one left: when people search most
  (`DirmoonWeb.NicheAdvice.season/1`), else what businesses pay Google for
  one ad click, else for an Existing Site its best position on Google or
  whether it has a page for it, else none.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Format
  alias Dirmoon.Niches.Niche
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Research.Run
  alias DirmoonWeb.NicheAdvice
  alias DirmoonWeb.Results.Figures
  alias DirmoonWeb.Results.NicheEvidence
  alias DirmoonWeb.Results.SitePage
  alias DirmoonWeb.RunDisplay

  @time_forms %{one: "time", other: "times"}
  @result_forms %{one: "result", other: "results"}
  @direct_forms %{one: "on Google is a business like yours", other: "on Google are businesses like yours"}

  attr :niche, Niche, required: true
  attr :parent, :map, required: true, doc: "`%{path:, label:}` of the view the Niche's page sits under"
  slot :inner_block, required: true, doc: "the Niche's `detail/1`"

  @doc "The Niche opened on its own: the breadcrumb, then its detail."
  def opened(assigns) do
    ~H"""
    <article
      id="niche-detail"
      data-niche-id={@niche.id}
      class="flex w-full max-w-[760px] min-w-0 flex-col gap-5"
    >
      <nav id="niche-breadcrumb" aria-label="Breadcrumb" class="min-w-0 text-[13px] text-on-app-muted">
        <ol class="m-0 flex list-none flex-wrap items-center gap-x-1.5 p-0">
          <li class="flex-none">
            <.link
              id="niche-breadcrumb-parent"
              patch={@parent.path}
              class="inline-flex min-h-target-min items-center text-on-app-2 underline decoration-app-line-strong underline-offset-4 transition-colors duration-150 hover:text-on-app hover:decoration-accent"
            >
              {@parent.label}
            </.link>
          </li>
          <li class="flex min-w-0 items-center gap-x-1.5">
            <span aria-hidden="true" class="flex-none">/</span>
            <span id="niche-breadcrumb-current" aria-current="page" class="min-w-0 break-words">
              {@niche.name}
            </span>
          </li>
        </ol>
      </nav>

      {render_slot(@inner_block)}
    </article>
    """
  end

  attr :run, Run, required: true
  attr :summary, :map, required: true, doc: "the Niche's summary (`Dirmoon.Niches.list_summaries/1`)"
  attr :detail, :map, required: true, doc: "`Dirmoon.Niches.niche_detail/3`"

  attr :niche_phrases, :any,
    required: true,
    doc: "the stream of the checked rows of `DirmoonWeb.Results.NicheEvidence.phrase_rows/2`"

  attr :other_niche_phrases, :any, required: true, doc: "the stream of its other rows"
  attr :show_all_niche_phrases, :boolean, required: true
  attr :price_check, PriceCheck, default: nil
  attr :competitor_page_count, :integer, required: true
  attr :page_comparison, :map, default: nil
  attr :site_page, :any, required: true, doc: "the address of the site's page for the Niche, nil for none, :unknown"
  attr :start_here?, :boolean, required: true

  attr :under_start_here_heading?, :boolean,
    default: false,
    doc: "shown under the answer view's Start Here heading, which says the label already when it would repeat it"

  attr :evidence_rows, :map, required: true, doc: "which evidence parts are open (`DirmoonWeb.Results.EvidenceRows`)"
  attr :heading, :string, values: ["h1", "h2"], required: true, doc: "the heading level of the Niche's name"

  @doc "The decision card and the evidence behind it."
  def detail(assigns) do
    %{summary: summary, run: run, detail: detail} = assigns
    extra_fact = most_useful_fact(%{summary: summary, detail: detail, run: run, site_page: assigns.site_page})
    plain_verdict = NicheAdvice.verdict(summary, run)
    explain_first_page_in = explain_first_page_in(%{heading: assigns.heading, verdict: plain_verdict, summary: summary})

    verdict =
      if explain_first_page_in == :verdict, do: RunDisplay.explain_first_page(plain_verdict), else: plain_verdict

    assigns =
      assign(assigns,
        advice: NicheAdvice.advice(summary, %{start_here?: assigns.start_here?}),
        label?: not (assigns.under_start_here_heading? and NicheAdvice.start_here_heading(summary).repeats_label?),
        highlighted?: assigns.under_start_here_heading? and summary.recommendation == :go,
        verdict: verdict,
        explain_first_page_in: explain_first_page_in,
        place_phrase: RunDisplay.place_phrase(summary.place, run),
        extra_fact: extra_fact,
        evidence_site_page: if(extra_fact.kind == :site_page, do: :unknown, else: assigns.site_page)
      )

    ~H"""
    <section
      id="niche-decision"
      data-kind={@advice.kind}
      class={[
        "box-border flex min-w-0 flex-col gap-[18px] rounded-panel border border-app-line-strong bg-app-raised p-8 max-sm:p-5",
        @highlighted? && "shadow-prompt"
      ]}
    >
      <span :if={@label?} id="niche-label" class={["text-sm font-semibold", @advice.class]}>
        {@advice.label}
      </span>
      <.dynamic_tag
        tag_name={@heading}
        id="niche-name"
        class="m-0 text-[34px] leading-[1.15] font-bold tracking-[-0.02em] break-words max-sm:text-[28px]"
      >
        {@summary.niche.name}
      </.dynamic_tag>
      <p id="niche-verdict" class="m-0 text-lg leading-normal text-on-app-2 max-sm:text-base">
        {@verdict}
      </p>

      <div
        id="niche-facts"
        class="grid grid-cols-[repeat(auto-fit,minmax(min(180px,100%),1fr))] gap-2.5"
      >
        <.fact
          id="niche-fact-demand"
          value={"#{Format.integer(@summary.demand)} #{Format.plural(@summary.demand, time_forms())} a month"}
        >
          people search for this {@place_phrase}
        </.fact>
        <.first_page_fact counts={@summary.first_page} explain?={@explain_first_page_in == :fact} />
        <.extra_fact fact={@extra_fact} />
      </div>
    </section>

    <NicheEvidence.evidence
      run={@run}
      summary={@summary}
      detail={@detail}
      niche_phrases={@niche_phrases}
      other_niche_phrases={@other_niche_phrases}
      show_all_niche_phrases={@show_all_niche_phrases}
      price_check={@price_check}
      competitor_page_count={@competitor_page_count}
      page_comparison={@page_comparison}
      site_page={@evidence_site_page}
      rows={@evidence_rows}
      explain_first_page?={@explain_first_page_in == :evidence}
    />
    """
  end

  attr :id, :string, required: true
  attr :value, :string, required: true
  slot :inner_block, required: true

  defp fact(assigns) do
    ~H"""
    <div
      id={@id}
      class="flex min-w-0 flex-col gap-0.5 rounded-tile border border-app-line bg-app-chrome px-4 py-3.5"
    >
      <span data-part="value" class="text-[22px] leading-tight font-bold break-words">{@value}</span>
      <span data-part="note" class="text-[13px] leading-normal break-words text-on-app-muted">
        {render_slot(@inner_block)}
      </span>
    </div>
    """
  end

  attr :counts, :map, required: true, doc: "the summary's first-page counts, nil when no Phrase was checked"
  attr :explain?, :boolean, required: true, doc: "whether this is the page's first mention of Google's first page"

  defp first_page_fact(%{counts: nil} = assigns) do
    ~H"""
    <.fact id="niche-fact-first-page" value="Not checked">
      {first_page_words("who is on Google's first page", @explain?)}
    </.fact>
    """
  end

  defp first_page_fact(%{counts: %{total: 0}} = assigns) do
    ~H"""
    <.fact id="niche-fact-first-page" value="No results">
      {first_page_words("on Google's first page for these searches", @explain?)}
    </.fact>
    """
  end

  defp first_page_fact(%{counts: %{direct: direct, total: total}} = assigns) do
    assigns =
      assign(assigns,
        value: "#{direct} of #{Format.integer(total)} #{Format.plural(total, @result_forms)}",
        note: Format.plural(direct, @direct_forms)
      )

    ~H"""
    <.fact id="niche-fact-first-page" value={@value}>{@note}</.fact>
    """
  end

  attr :fact, :map, required: true

  defp extra_fact(%{fact: %{kind: :season}} = assigns) do
    ~H"""
    <.fact id="niche-fact-season" value={@fact.season}>is when people search most</.fact>
    """
  end

  defp extra_fact(%{fact: %{kind: :cpc}} = assigns) do
    ~H"""
    <.fact id="niche-fact-cpc" value={Format.usd(@fact.cpc)}>
      is what businesses pay Google for one ad click
    </.fact>
    """
  end

  defp extra_fact(%{fact: %{kind: :position}} = assigns) do
    ~H"""
    <.fact id="niche-fact-position" value={Figures.position(@fact.position)}>
      is your site's best position on Google
    </.fact>
    """
  end

  defp extra_fact(%{fact: %{kind: :site_page}} = assigns) do
    ~H"""
    <div
      id="niche-fact-site-page"
      class="flex min-w-0 flex-col justify-center rounded-tile border border-app-line bg-app-chrome px-4 py-3.5"
    >
      <SitePage.line
        id="niche-site-page"
        site_page={@fact.site_page}
        linked
        class="text-sm leading-normal"
      />
    </div>
    """
  end

  defp extra_fact(assigns), do: ~H""

  defp explain_first_page_in(%{heading: "h2"}), do: nil

  defp explain_first_page_in(%{verdict: verdict, summary: summary}) do
    cond do
      RunDisplay.explain_first_page(verdict) != verdict -> :verdict
      is_nil(summary.first_page) or summary.first_page.total == 0 -> :fact
      true -> :evidence
    end
  end

  defp first_page_words(words, true), do: RunDisplay.explain_first_page(words)
  defp first_page_words(words, false), do: words

  defp most_useful_fact(%{summary: summary, detail: detail, run: run, site_page: site_page}) do
    season = NicheAdvice.season(detail.trend)

    cond do
      season -> %{kind: :season, season: season}
      summary.cpc -> %{kind: :cpc, cpc: summary.cpc}
      run.mode != :existing_site -> %{kind: :none}
      detail.best_position -> %{kind: :position, position: detail.best_position}
      site_page != :unknown -> %{kind: :site_page, site_page: site_page}
      true -> %{kind: :none}
    end
  end

  defp time_forms, do: @time_forms
end
