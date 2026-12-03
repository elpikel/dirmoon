defmodule DirmoonWeb.Results.NichesView do
  @moduledoc """
  The results screen's view of every Niche on offer (`?view=topics`), to
  compare them: how many Niches are Go (easy to get onto Google's first
  page), how to read a row, the legend of
  the first-page bar, the Niches under their Recommendation (Go, Harder, Skip,
  each with its count, an empty one left out) in rank order, and the Start
  Here Niche named under its heading ("Your best chance: <name>",
  `DirmoonWeb.NicheAdvice.start_here_heading/1`) with why (no action).

  Each row shows the Niche's Demand in words with a bar scaled to the highest
  Demand listed and who holds Google's first pages of its checked Phrases in
  three parts (businesses like yours, the weak Page Types, the rest), and
  opens the Niche's detail. On a phone a row's cells stack, so no row scrolls.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Format
  alias Dirmoon.Research.Run
  alias DirmoonWeb.NicheAdvice
  alias DirmoonWeb.Results.FirstPageBar
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.Results.SitePage

  @sections [
    %{recommendation: :go, heading: "Go for these", class: "text-app-good"},
    %{recommendation: :harder, heading: "Harder to get onto Google's first page", class: "text-app-warn"},
    %{recommendation: :skip, heading: "Skip: almost nobody searches", class: "text-on-app-2"}
  ]

  @verb_forms %{one: "is", other: "are"}
  @first_page_explained "the first 10 results it shows"
  @time_forms %{one: "time", other: "times"}

  @row_columns "sm:grid sm:grid-cols-[minmax(0,2.2fr)_minmax(0,1.5fr)_minmax(0,1.7fr)_120px] sm:items-center sm:gap-5"

  attr :run, Run, required: true

  attr :niches, :list,
    required: true,
    doc: "the summaries of the Niches on offer in rank order, each with its `site_page`"

  attr :start_here, :map, required: true, doc: "the Start Here summary, nil when there is none"

  @doc "The whole view: how many are Go, how to read it, legend, the three lists and the Start Here Niche."
  def niches(assigns) do
    %{niches: niches, start_here: start_here} = assigns
    by_recommendation = Enum.group_by(niches, & &1.recommendation)

    assigns =
      assign(assigns,
        sections: sections(by_recommendation),
        highest_demand: niches |> Enum.map(& &1.demand) |> Enum.max(fn -> 0 end),
        start_here_id: start_here && start_here.niche.id,
        go_count_sentence: opening_sentence(by_recommendation, length(niches)),
        row_columns: @row_columns
      )

    ~H"""
    <div id="niches-view" class="flex min-w-0 flex-col gap-6">
      <div class="flex flex-col gap-2.5">
        <p
          :if={@niches != []}
          id="niches-go-count"
          class="m-0 max-w-[820px] text-[22px] leading-snug font-bold tracking-[-0.01em] break-words"
        >
          {@go_count_sentence}
        </p>
        <p
          :if={@niches != []}
          id="results-explainer"
          class="m-0 max-w-[760px] text-[15px] leading-[1.55] text-on-app-2"
        >
          Each row is one thing people look for, with all the ways they type it put together. The first bar shows how many times a month people type them. The second shows who holds Google's first page today.
        </p>
        <p :if={@niches == []} id="niches-empty" class="m-0 text-[15px] text-on-app-muted">
          Nothing is left to choose from.
        </p>
      </div>

      <FirstPageBar.legend :if={@niches != []} id="niches-legend" />

      <section
        :for={section <- @sections}
        id={"niches-#{section.recommendation}"}
        class="flex flex-col gap-2"
      >
        <h2 class={["m-0 text-lg font-bold", section.class]}>
          {section.heading} · {length(section.niches)}
        </h2>
        <div class="overflow-hidden rounded-panel border border-app-line bg-app-raised">
          <div
            aria-hidden="true"
            class={[
              "bg-app-chrome px-5 py-3 font-mono text-[11px] font-medium uppercase tracking-[0.06em] text-on-app-muted max-sm:hidden",
              @row_columns
            ]}
          >
            <span>Name</span><span>Typed a month</span><span>Who is on Google's first page</span><span></span>
          </div>
          <ul class="m-0 flex list-none flex-col p-0">
            <.row
              :for={summary <- section.niches}
              run={@run}
              summary={summary}
              highest_demand={@highest_demand}
              start_here?={summary.niche.id == @start_here_id}
            />
          </ul>
        </div>
      </section>

      <.my_pick :if={@start_here} summary={@start_here} />
    </div>
    """
  end

  attr :run, Run, required: true
  attr :summary, :map, required: true
  attr :highest_demand, :integer, required: true
  attr :start_here?, :boolean, required: true

  defp row(assigns) do
    %{summary: summary, highest_demand: highest_demand} = assigns

    assigns =
      assign(assigns,
        dom_id: "niche-row-#{summary.niche.id}",
        skip?: summary.recommendation == :skip,
        advice: NicheAdvice.advice(summary, %{start_here?: assigns.start_here?}),
        demand_width: demand_width(summary.demand, highest_demand),
        demand_unit: " #{Format.plural(summary.demand, @time_forms)} a month",
        row_columns: @row_columns
      )

    ~H"""
    <li
      id={@dom_id}
      class={[
        "flex flex-col gap-2 border-t border-app-line px-5 first:border-t-0 sm:first:border-t",
        if(@skip?, do: "py-2.5 text-on-app-muted", else: "py-3.5"),
        @row_columns
      ]}
    >
      <span class="flex min-w-0 flex-col gap-1">
        <span class={["break-words", if(@skip?, do: "text-sm", else: "text-[15px] font-semibold")]}>
          {@summary.niche.name}
        </span>
        <span
          :if={not @skip? and @summary.first_page != nil}
          data-part="advice"
          class={["text-xs font-medium", @advice.class]}
        >
          {@advice.label}
        </span>
        <SitePage.line
          :if={not @skip?}
          id={"#{@dom_id}-site-page"}
          site_page={@summary.site_page}
          class="text-xs"
        />
      </span>
      <span class="flex items-center gap-2.5">
        <span data-part="demand" class="min-w-11 text-right font-mono text-[13px] font-medium">
          {Format.integer(@summary.demand)}<span class="sm:sr-only">{@demand_unit}</span>
        </span>
        <span aria-hidden="true" class="h-2.5 flex-1 overflow-hidden rounded-pill bg-app-selected">
          <span
            data-part="demand-bar"
            class={["block h-full rounded-pill", if(@skip?, do: "bg-on-app-muted", else: "bg-on-app")]}
            style={"width: #{@demand_width}%"}
          ></span>
        </span>
      </span>
      <.first_page
        dom_id={@dom_id}
        counts={@summary.first_page}
        unchecked={if(@skip?, do: "Too few searches", else: "First page not checked")}
      />
      <.link
        id={"#{@dom_id}-open"}
        patch={Paths.niche(@run, @summary.niche.id)}
        class="inline-flex min-h-target-min items-center self-start text-sm font-medium text-on-app underline underline-offset-2"
      >
        Open
      </.link>
    </li>
    """
  end

  attr :dom_id, :string, required: true
  attr :counts, :map, required: true, doc: "the first-page counts, nil when no Phrase was checked"
  attr :unchecked, :string, required: true, doc: "what the row says when its first page wasn't checked"

  defp first_page(%{counts: nil} = assigns) do
    ~H"""
    <span id={"#{@dom_id}-unchecked"} class="text-xs text-on-app-muted">{@unchecked}</span>
    """
  end

  defp first_page(%{counts: %{total: 0}} = assigns) do
    ~H"""
    <span id={"#{@dom_id}-no-results"} class="text-xs text-on-app-muted">
      Google showed no results
    </span>
    """
  end

  defp first_page(assigns) do
    ~H"""
    <FirstPageBar.bar id={"#{@dom_id}-first-page"} counts={@counts} />
    """
  end

  attr :summary, :map, required: true

  defp my_pick(assigns) do
    assigns =
      assign(assigns,
        advice: NicheAdvice.advice(assigns.summary, %{start_here?: true}),
        heading: NicheAdvice.start_here_heading(assigns.summary).heading
      )

    ~H"""
    <section
      id="my-pick"
      data-niche-id={@summary.niche.id}
      class="box-border flex min-w-0 flex-col gap-1 rounded-panel border border-app-line-strong bg-app-raised px-6 py-[22px] max-sm:p-5"
    >
      <h2 id="my-pick-name" class="m-0 text-[17px] font-bold break-words">
        {@heading}: {@summary.niche.name}
      </h2>
      <p id="my-pick-reasons" class="m-0 text-sm leading-normal text-on-app-2">
        {@advice.demand} {@advice.competition}
      </p>
    </section>
    """
  end

  defp sections(by_recommendation) do
    for section <- @sections,
        listed = Map.get(by_recommendation, section.recommendation, []),
        listed != [],
        do: Map.put(section, :niches, listed)
  end

  # When every one is a Skip the reason is that nobody searches, not who
  # holds Google's first page, so the sentence says that instead.
  defp opening_sentence(by_recommendation, niche_count) do
    skip_count = by_recommendation |> Map.get(:skip, []) |> length()
    go_count = by_recommendation |> Map.get(:go, []) |> length()

    if skip_count == niche_count,
      do: all_skip_sentence(niche_count),
      else: go_count_sentence(go_count, niche_count)
  end

  defp all_skip_sentence(1), do: "Almost nobody searches for it."
  defp all_skip_sentence(niche_count), do: "Almost nobody searches for any of the #{niche_count}."

  defp go_count_sentence(1, 1), do: "It is easy to get onto Google's first page, #{@first_page_explained}."
  defp go_count_sentence(0, 1), do: "It isn't easy to get onto Google's first page, #{@first_page_explained}."

  defp go_count_sentence(0, niche_count),
    do: "None of the #{niche_count} is easy to get onto Google's first page, #{@first_page_explained}."

  defp go_count_sentence(go_count, niche_count) do
    "#{go_count} of the #{niche_count} #{Format.plural(go_count, @verb_forms)} easy to get onto Google's first page, " <>
      "#{@first_page_explained}."
  end

  defp demand_width(_demand, 0), do: 0
  defp demand_width(demand, highest_demand), do: round(demand * 100 / highest_demand)
end
