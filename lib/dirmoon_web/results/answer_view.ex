defmodule DirmoonWeb.Results.AnswerView do
  @moduledoc """
  The results screen's answer view, the one it opens with: the Answer
  (`answer/1`) with its headline, its notes when they apply and three facts
  (`DirmoonWeb.ResultsAnswer`); for an Existing Site, the site's top
  problems to fix first (`site_fixes/1`), inside Start Here or on their own
  when there is no Start Here Niche; the Start Here Niche (`start_here/1`)
  presented as on its own page, its decision card and its evidence (`DirmoonWeb.Results.NicheDetail.detail/1`); up to
  three more Niches worth going after (`runners_up/1`);
  the Skip Niches, each with how often people search for it (`skip_list/1`); and where the
  numbers come from, with links to the two lists of Phrases (`sources/1`).

  Every other Niche links to its own page on the same screen, under all
  topics (`DirmoonWeb.Results.Paths.niche/2`).
  Everything stacks on a phone; nothing here shows a cost.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Format
  alias Dirmoon.Research.Run
  alias Dirmoon.SiteScans.SiteScan
  alias Dirmoon.WebPage.HostName
  alias DirmoonWeb.NicheAdvice
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.Results.SitePage
  alias DirmoonWeb.ResultsAnswer
  alias DirmoonWeb.RunDisplay
  alias DirmoonWeb.SiteScanAdvice

  @runners_up 3
  @site_fixes_shown 3

  @time_forms %{one: "time", other: "times"}
  @phrase_forms %{one: "search", other: "searches"}
  @problem_forms %{one: "problem", other: "problems"}

  attr :answer, :map, required: true, doc: "`Dirmoon.Niches.answer/2`"
  attr :run, Run, required: true

  @doc """
  The Answer: the headline as the screen's h1, its good-news clause ("Yes,
  people search for this") over the lime underline, then the whole-world note and
  the no-topic line when they apply, the three facts as tiles and, under
  them, what the Answer can't say (`DirmoonWeb.ResultsAnswer.notes/2`).
  """
  def answer(assigns) do
    assigns =
      assign(assigns,
        facts: ResultsAnswer.facts(assigns.answer, assigns.run),
        headline: ResultsAnswer.headline_parts(assigns.answer),
        world_note: RunDisplay.whole_world_note(assigns.run),
        no_niches_note: ResultsAnswer.no_niches_note(assigns.answer),
        notes: ResultsAnswer.notes(assigns.answer, assigns.run)
      )

    ~H"""
    <section
      id="answer"
      data-band={@answer.band}
      class="box-border flex flex-col gap-5 rounded-panel border border-app-line bg-app-raised p-8 max-sm:p-5"
    >
      <h1
        id="results-headline"
        class="m-0 max-w-[820px] text-[40px] leading-[1.1] font-bold tracking-[-0.02em] break-words max-sm:text-[30px]"
      >
        <.underlined :if={@headline.good_news}>{@headline.good_news}</.underlined>{@headline.rest}
      </h1>
      <p
        :if={@no_niches_note}
        id="answer-no-niches-note"
        class="m-0 max-w-[760px] text-[15px] leading-normal text-on-app-2"
      >
        {@no_niches_note}
      </p>
      <p
        :if={@world_note}
        id="answer-world-note"
        class="m-0 max-w-[760px] text-[13px] leading-normal text-on-app-muted"
      >
        {@world_note}
      </p>
      <div
        :if={@answer.band != :no_niches}
        id="answer-facts"
        class="grid grid-cols-[repeat(auto-fit,minmax(min(240px,100%),1fr))] gap-3"
      >
        <div
          :for={fact <- @facts}
          id={"answer-fact-#{fact.id}"}
          class="flex flex-col gap-1.5 rounded-tile border border-app-line bg-app-chrome p-[18px]"
        >
          <span class="text-[13px] text-on-app-muted">{fact.question}</span>
          <span data-part="value" class="text-[26px] font-bold tracking-[-0.01em] break-words">
            {fact.value}
          </span>
          <span data-part="note" class="text-[13px] leading-normal text-on-app-2">{fact.note}</span>
        </div>
      </div>
      <ul
        :if={@notes != []}
        id="answer-notes"
        class="m-0 flex max-w-[820px] list-none flex-col gap-3 border-t border-app-line p-0 pt-5"
      >
        <li
          :for={note <- @notes}
          id={"answer-note-#{note.id}"}
          class="flex items-start gap-2.5 text-[15px] leading-normal break-words text-on-app-2"
        >
          <.icon name="hero-information-circle" class="mt-0.5 size-5 flex-none text-on-app-muted" />
          <span class="min-w-0">
            {note.text}
            <.link
              :if={note[:link]}
              href={note.link.path}
              class="font-medium whitespace-nowrap text-on-app underline underline-offset-2"
            >
              {note.link.label}
            </.link>
          </span>
        </li>
      </ul>
    </section>
    """
  end

  attr :run, Run, required: true
  attr :summary, :map, required: true, doc: "the Start Here Niche's summary (`Dirmoon.Niches.list_summaries/1`)"

  attr :site_report, :map,
    default: nil,
    doc: "an Existing Site's `Dirmoon.SiteScans.report/2`, nil for a New Idea"

  slot :inner_block, required: true, doc: "the Start Here Niche's `DirmoonWeb.Results.NicheDetail.detail/1`"

  @doc """
  The Start Here Niche: the section's heading and the plain line under it
  (`DirmoonWeb.NicheAdvice.start_here_heading/1`), the site's problems to fix
  first (`site_fixes/1`) when there is a site, then the Niche presented as on
  its own page.
  """
  def start_here(assigns) do
    assigns = assign(assigns, title: NicheAdvice.start_here_heading(assigns.summary))

    ~H"""
    <section
      id="start-here"
      data-niche-id={@summary.niche.id}
      class="flex w-full max-w-[760px] min-w-0 flex-col gap-5"
    >
      <div class="flex flex-col gap-1.5">
        <h2 id="start-here-heading" class="m-0 text-[22px] font-bold tracking-[-0.01em]">
          {@title.heading}
        </h2>
        <p id="start-here-intro" class="m-0 text-[15px] leading-normal text-on-app-2">
          {@title.intro}
        </p>
      </div>
      <.site_fixes :if={@site_report} run={@run} report={@site_report} />
      {render_slot(@inner_block)}
    </section>
    """
  end

  attr :run, Run, required: true
  attr :report, :map, required: true, doc: "the run's `Dirmoon.SiteScans.report/2`"

  @doc """
  What to fix on the site before anything else: while the scan reads the
  site, how far it got; once it is done, its first three problems in the
  order "Your site" shows them (`DirmoonWeb.SiteScanAdvice.findings_by_question/1`), each as what is wrong, with how many more
  there are and a link to "Your site". Nothing for a failed scan, a run
  without one, or a scan with no problem.
  """
  def site_fixes(%{report: %{scan: %SiteScan{status: :scanning} = scan}} = assigns) do
    assigns = assign(assigns, progress_line: SiteScanAdvice.progress_line(scan, HostName.to_unicode(assigns.run.domain)))

    ~H"""
    <p
      id="site-fixes-progress"
      role="status"
      class="m-0 min-w-0 rounded-tile border border-app-line bg-app-raised px-5 py-3.5 text-sm leading-normal break-words text-on-app-2"
    >
      {@progress_line}
    </p>
    """
  end

  def site_fixes(%{report: %{scan: %SiteScan{status: :done}, findings: findings}} = assigns) do
    problems =
      findings
      |> SiteScanAdvice.findings_by_question()
      |> Enum.flat_map(& &1.findings)
      |> Enum.filter(&(&1.level == :problem))

    assigns =
      assign(assigns,
        problems: Enum.take(problems, @site_fixes_shown),
        more: length(problems) - @site_fixes_shown
      )

    ~H"""
    <section
      :if={@problems != []}
      id="site-fixes"
      class="box-border flex min-w-0 flex-col gap-3 rounded-tile border border-warn bg-app-raised p-5"
    >
      <h3 class="m-0 text-[17px] leading-snug font-bold">Fix these on your site first</h3>
      <ol class="m-0 flex list-none flex-col gap-2 p-0 text-[15px] leading-normal text-on-app">
        <li
          :for={{problem, number} <- Enum.with_index(@problems, 1)}
          id={"site-fix-#{number}"}
          data-check={problem.check}
          class="flex min-w-0 gap-2.5 break-words"
        >
          <span aria-hidden="true" class="mt-2 size-2 flex-none rounded-pill bg-warn"></span>
          <span class="min-w-0">{SiteScanAdvice.sentences(problem).title}</span>
        </li>
      </ol>
      <p :if={@more > 0} id="site-fixes-more" class="m-0 text-[13px] text-on-app-muted">
        and {@more} more {Format.plural(@more, problem_forms())}
      </p>
      <.link
        id="site-fixes-link"
        navigate={~p"/app/runs/#{@run}/site"}
        class="inline-flex min-h-target-min items-center gap-1.5 self-start text-sm font-medium text-on-app underline underline-offset-2"
      >
        See all on Your site <.icon name="hero-arrow-right-mini" class="size-4 flex-none" />
      </.link>
    </section>
    """
  end

  def site_fixes(assigns), do: ~H""

  attr :run, Run, required: true

  attr :niches, :list,
    required: true,
    doc: "the Go and Harder summaries after Start Here, in rank order, each with its `site_page`"

  @doc """
  Up to three more Niches worth going after as cards, each with its label and
  Demand, name, who is on Google's first page and a link to its detail; when
  more remain, a link to all the topics saying how many.
  """
  def runners_up(assigns) do
    more = length(assigns.niches) - @runners_up

    assigns =
      assign(assigns,
        cards: Enum.take(assigns.niches, @runners_up),
        more: more,
        all_niches_path: Paths.view(assigns.run, :niches)
      )

    ~H"""
    <section id="runners-up" class="flex flex-col gap-3">
      <h2 class="m-0 text-[22px] font-bold tracking-[-0.01em]">
        Also worth going after
      </h2>
      <div class="grid grid-cols-[repeat(auto-fit,minmax(min(280px,100%),1fr))] gap-3">
        <.runner_up :for={summary <- @cards} run={@run} summary={summary} />
      </div>
      <.link
        :if={@more > 0}
        id="runners-up-more"
        patch={@all_niches_path}
        class="inline-flex min-h-target-min items-center self-start text-sm font-medium text-on-app underline underline-offset-2"
      >
        See {@more} more
      </.link>
    </section>
    """
  end

  attr :run, Run, required: true
  attr :niches, :list, required: true, doc: "the Skip summaries still on offer, in rank order"

  attr :place_phrase, :string,
    required: true,
    doc: ~s{where the run is judged, as `DirmoonWeb.RunDisplay.place_phrase/2` says it ("in Poland", "worldwide")}

  @doc """
  The Skip Niches as a plain list: each name, linked to its detail, and how
  many times a month people search for it where the run is judged.
  """
  def skip_list(assigns) do
    ~H"""
    <section id="skip-list" class="flex flex-col gap-3">
      <h2 class="m-0 text-[22px] font-bold tracking-[-0.01em]">Don't spend time on these</h2>
      <ul class="m-0 flex list-none flex-col gap-2 p-0 text-[15px] leading-normal text-on-app-2">
        <li
          :for={summary <- @niches}
          id={"skip-niche-#{summary.niche.id}"}
          class="min-w-0 break-words"
        >
          <.link
            id={"skip-niche-#{summary.niche.id}-open"}
            patch={Paths.niche(@run, summary.niche.id)}
            class="font-medium text-on-app underline underline-offset-2"
          >
            {summary.niche.name}
          </.link>
          {skip_reason(summary.demand, @place_phrase)}
        </li>
      </ul>
    </section>
    """
  end

  attr :run, Run, required: true
  attr :kept, :integer, required: true, doc: "how many Phrases the run kept"
  attr :rejected, :integer, required: true, doc: "how many it left out"

  @doc "Where the numbers come from, with links to all the kept Phrases and the ones left out."
  def sources(assigns) do
    ~H"""
    <footer
      id="answer-sources"
      class="flex flex-wrap items-center gap-x-5 gap-y-2 border-t border-app-line pt-2 text-[13px] text-on-app-muted"
    >
      <span>Where the numbers come from: Google's own figures for advertisers.</span>
      <.link
        id="answer-sources-phrases"
        patch={Paths.view(@run, :phrases)}
        class="inline-flex min-h-target-min items-center text-on-app-2 underline underline-offset-2"
      >
        All {Format.integer(@kept)} {Format.plural(@kept, phrase_forms())}
      </.link>
      <.link
        id="answer-sources-rejected"
        patch={Paths.view(@run, :rejected)}
        class="inline-flex min-h-target-min items-center text-on-app-2 underline underline-offset-2"
      >
        {Format.integer(@rejected)} {Format.plural(@rejected, phrase_forms())} I left out, and why
      </.link>
    </footer>
    """
  end

  attr :run, Run, required: true
  attr :summary, :map, required: true

  defp runner_up(assigns) do
    assigns = assign(assigns, advice: NicheAdvice.advice(assigns.summary))

    ~H"""
    <article
      id={"runner-up-#{@summary.niche.id}"}
      class="box-border flex flex-col gap-2 rounded-tile border border-app-line bg-app-raised p-5"
    >
      <span data-part="label" class={["text-[13px] font-semibold", @advice.class]}>
        {@advice.label} · {typed(@summary.demand)}
      </span>
      <h3 class="m-0 text-lg font-bold break-words">{@summary.niche.name}</h3>
      <p data-part="competition" class="m-0 text-sm leading-normal text-on-app-2">
        {@advice.competition}
      </p>
      <SitePage.line
        id={"runner-up-#{@summary.niche.id}-site-page"}
        site_page={@summary.site_page}
        class="text-[13px]"
      />
      <.link
        id={"runner-up-#{@summary.niche.id}-open"}
        patch={Paths.niche(@run, @summary.niche.id)}
        class="mt-auto inline-flex min-h-target-min items-center self-start text-sm font-medium text-on-app underline underline-offset-2"
      >
        See the details
      </.link>
    </article>
    """
  end

  defp typed(demand), do: "typed #{typed_count(demand)} a month"

  defp skip_reason(0, place_phrase), do: "— almost nobody searches for it #{place_phrase}"

  defp skip_reason(demand, place_phrase),
    do: "— almost nobody searches for it: #{typed_count(demand)} a month #{place_phrase}"

  defp typed_count(count), do: "#{Format.integer(count)} #{Format.plural(count, @time_forms)}"

  defp phrase_forms, do: @phrase_forms
  defp problem_forms, do: @problem_forms
end
