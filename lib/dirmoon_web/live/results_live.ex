defmodule DirmoonWeb.ResultsLive do
  @moduledoc """
  Screen 3, Results (`/app/runs/:id/results`): one column under a row of
  views. The view lives in the URL
  (`?view=answer|topics|phrases|rejected`, the answer by default and for
  anything else, the old `niches` included): the answer view
  (`DirmoonWeb.Results.AnswerView`), every Niche on offer to compare
  (`DirmoonWeb.Results.NichesView`), all kept Phrases and the Rejected
  Phrases. Once results are ready exactly one view is marked current.
  `&niche=<id>` opens one of the run's Niches on offer
  (`DirmoonWeb.Results.NicheDetail`) as its own page, which always sits under
  all topics whatever view the address names (an older `?view=answer&niche=`
  link included): "All topics" is the current view and a breadcrumb leads back
  to it; any other id shows the view. A stored Rejected Niche stays out of
  every view. The answer view's Start Here presents its Niche the same way,
  decision card and evidence, without the breadcrumb (and without a
  label its heading already says), and the evidence
  works in place there too. An Existing Site run's views also
  lead to "Your site" (`DirmoonWeb.SiteScanLive`), and once its Site Scan's
  pages are matched to the Niches each one says whether the site has a page
  for it, and its answer view puts the site's top problems first in Start
  Here (`Dirmoon.SiteScans.report/2`, loaded only for that view). The
  screen follows the run, its Price Checks and, for an Existing Site, its
  Site Scan live.

  Before Step 7 has finished (`Run.results_ready?/1`) it shows the Phrases so
  far without any answer or Niche, and turns into the full results when the
  run says Step 7 is done. Until then the status row says how the run is
  going; once results are ready it shows what the owner asked about
  (`DirmoonWeb.Results.AskedAbout`) and the top bar's context says only
  "results", so the description is not shown twice. The status row's note
  names the Mode only for an Existing Site run.
  """
  use DirmoonWeb, :live_view

  alias Dirmoon.Billing
  alias Dirmoon.Format
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Niches.Recommendation
  alias Dirmoon.Phrases
  alias Dirmoon.PriceChecks
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.StatusLine
  alias Dirmoon.SiteScans
  alias DirmoonWeb.PageComparison
  alias DirmoonWeb.Results.AnswerView
  alias DirmoonWeb.Results.AskedAbout
  alias DirmoonWeb.Results.EvidenceRows
  alias DirmoonWeb.Results.Figures
  alias DirmoonWeb.Results.NicheDetail
  alias DirmoonWeb.Results.NicheEvidence
  alias DirmoonWeb.Results.NichesView
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.RunDisplay

  @not_found_message "Research not found"
  @list_limit 500

  @view_labels %{answer: "Answer", niches: "All topics", phrases: "All searches", rejected: "Searches I left out"}

  @ready_context "results"

  @used_price_check_forms %{one: "competitor price check is", other: "competitor price checks are"}

  @price_check_errors %{
    not_found: "Topic not found",
    run_not_ready: "I'll check prices when the results are ready",
    no_competitors: "No business like yours is on Google's first page, so I have no prices to check"
  }

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      active={:runs}
      context={@context_line}
      note={mode_note(@run)}
    >
      <:status>
        <span :if={not @ready?} id="results-status-line">{@status_line}</span>
        <AskedAbout.asked_about :if={@ready?} run={@run} expanded?={@description_expanded?} />
      </:status>
      <section
        id="results"
        class="mx-auto box-border flex w-full max-w-[1040px] min-w-0 flex-col gap-7 px-6 pt-6 pb-12 max-sm:px-4"
      >
        <nav id="results-views" aria-label="Views" class="flex flex-wrap gap-2">
          <.view_link
            id="view-answer"
            label={view_label(:answer)}
            active={@view == :answer}
            patch={@ready? && Paths.view(@run, :answer)}
          />
          <.view_link
            id="view-niches"
            label={view_label(:niches)}
            count={@counts.niches}
            active={@view == :niches}
            patch={@ready? && Paths.view(@run, :niches)}
          />
          <.view_link
            id="view-phrases"
            label={view_label(:phrases)}
            count={@counts.kept}
            active={@view == :phrases}
            patch={Paths.view(@run, :phrases)}
          />
          <.view_link
            id="view-rejected"
            label={view_label(:rejected)}
            count={@counts.rejected}
            active={@view == :rejected}
            patch={@ready? && Paths.view(@run, :rejected)}
          />
          <.link
            :if={@run.mode == :existing_site}
            id="view-site"
            navigate={~p"/app/runs/#{@run}/site"}
            class="inline-flex min-h-target-min items-center gap-1.5 rounded-control px-3 text-sm font-medium text-on-app-muted no-underline transition-colors duration-150 hover:bg-app-selected hover:text-on-app"
          >
            Your site <.icon name="hero-arrow-right-mini" class="size-4 flex-none" />
          </.link>
        </nav>

        <h1
          :if={@content in [:niches, :phrases, :rejected]}
          id="results-headline"
          class="sr-only"
        >
          {view_label(@view)}
        </h1>

        <.not_ready :if={not @ready?} run={@run} />

        <div :if={@content == :answer} id="answer-view" class="flex flex-col gap-7">
          <AnswerView.answer answer={@answer} run={@run} />
          <AnswerView.site_fixes
            :if={is_nil(@focused) and @site_report}
            run={@run}
            report={@site_report}
          />
          <AnswerView.start_here
            :if={@focused}
            run={@run}
            summary={@focused}
            site_report={@site_report}
          >
            <NicheDetail.detail
              run={@run}
              summary={@focused}
              detail={@detail}
              niche_phrases={@streams.niche_phrases}
              show_all_niche_phrases={@show_all_niche_phrases}
              price_check={@price_check}
              competitor_page_count={@competitor_page_count}
              page_comparison={@page_comparison}
              site_page={@focused.site_page}
              start_here?
              under_start_here_heading?
              evidence_rows={@evidence_rows}
              heading="h2"
            />
          </AnswerView.start_here>
          <AnswerView.runners_up :if={@runners_up != []} run={@run} niches={@runners_up} />
          <AnswerView.skip_list
            :if={@skip_niches != []}
            run={@run}
            niches={@skip_niches}
            place_phrase={RunDisplay.place_phrase(@answer.place, @run)}
          />
          <AnswerView.sources run={@run} kept={@counts.kept} rejected={@counts.rejected} />
        </div>

        <NichesView.niches
          :if={@content == :niches}
          run={@run}
          niches={@niches_on_offer}
          start_here={@focused}
        />

        <div :if={@content in [:phrases, :rejected]} class="flex min-w-0 flex-col gap-4">
          <p
            :if={@ready? and @content == :phrases}
            id="results-explainer"
            class="m-0 text-[15px] leading-normal text-on-app-2"
          >
            What people type into Google, how many times a month, and the ad click price.
          </p>
          <div class="overflow-hidden rounded-tile border border-app-line bg-app-raised">
            <.phrase_list
              :if={@content == :phrases}
              id="phrases"
              rows={@streams.phrases}
              shown={min(@counts.kept, @list_limit)}
              total={@counts.kept}
              empty="No searches yet."
            />
            <.phrase_list
              :if={@content == :rejected}
              id="rejected-phrases"
              rows={@streams.rejected_phrases}
              shown={min(@counts.rejected, @list_limit)}
              total={@counts.rejected}
              empty="I left no search out."
            />
          </div>
        </div>

        <NicheDetail.opened
          :if={@content == :detail}
          niche={@focused.niche}
          parent={%{path: Paths.view(@run, :niches), label: view_label(:niches)}}
        >
          <NicheDetail.detail
            run={@run}
            summary={@focused}
            detail={@detail}
            niche_phrases={@streams.niche_phrases}
            show_all_niche_phrases={@show_all_niche_phrases}
            price_check={@price_check}
            competitor_page_count={@competitor_page_count}
            page_comparison={@page_comparison}
            site_page={@focused.site_page}
            start_here?={@focused.niche.id == @start_here_id}
            evidence_rows={@evidence_rows}
            heading="h1"
          />
        </NicheDetail.opened>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Research.get_run(socket.assigns.current_scope, id) do
      %Run{} = run ->
        if connected?(socket), do: subscribe(run)

        {:ok,
         socket
         |> assign(
           run: run,
           show_all_niche_phrases: false,
           description_expanded?: false,
           evidence_rows: EvidenceRows.new()
         )
         |> stream_configure(:phrases, dom_id: &"phrases-#{&1.id}")
         |> stream_configure(:rejected_phrases, dom_id: &"rejected-phrases-#{&1.id}")
         |> stream_configure(:niche_phrases, dom_id: &"niche-phrases-#{&1.id}")}

      nil ->
        {:ok, redirect_not_found(socket)}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    requested = %{view: Paths.view_for_param(params["view"]), niche_id: requested_niche_id(params)}

    {:noreply,
     socket
     |> assign(requested: requested, show_all_niche_phrases: false, evidence_rows: EvidenceRows.new())
     |> load_results()}
  end

  @impl true
  def handle_info({:run_updated, _run_id}, socket), do: {:noreply, reload_run(socket)}

  def handle_info({:run_progress, _run_id, _progress}, socket), do: {:noreply, socket}

  def handle_info({:step_progress, _run_id, _step_number}, socket), do: {:noreply, socket}

  def handle_info({:price_check_updated, _niche_id}, socket), do: {:noreply, reload_run(socket)}

  def handle_info({:site_scan_updated, _run_id}, socket), do: {:noreply, reload_run(socket)}

  @impl true
  def handle_event(
        "check_prices",
        _params,
        %{assigns: %{content: content, focused: %{niche: %Niche{id: niche_id}}}} = socket
      )
      when content in [:answer, :detail] do
    case PriceChecks.start(socket.assigns.current_scope, niche_id) do
      {:ok, _price_check} ->
        {:noreply, load_results(socket)}

      {:error, reason} ->
        message = price_check_error(reason)
        {:noreply, socket |> put_flash(:error, message) |> load_results()}
    end
  end

  def handle_event("toggle_description", _params, socket) do
    {:noreply, update(socket, :description_expanded?, &(not &1))}
  end

  def handle_event("show_all_niche_phrases", _params, socket) do
    {:noreply, socket |> assign(:show_all_niche_phrases, true) |> load_results()}
  end

  def handle_event("toggle_evidence", %{"row" => row}, socket) do
    case EvidenceRows.parse(row) do
      {:ok, part} -> {:noreply, update(socket, :evidence_rows, &EvidenceRows.toggle(&1, part))}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("open_first_page", %{"id" => id}, socket) do
    case EvidenceRows.parse("first-page-#{id}") do
      {:ok, {:first_page, phrase_id}} ->
        {:noreply,
         socket
         |> update(:evidence_rows, &EvidenceRows.open_first_page(&1, phrase_id))
         |> push_event("niche-evidence:scroll", %{id: "first-page-#{phrase_id}"})}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event(action, _params, socket) when action in ["choose", "reject", "check_prices"], do: {:noreply, socket}

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :count, :integer, default: nil, doc: "how many items the view holds, nil to show none"
  attr :active, :boolean, required: true
  attr :patch, :any, required: true, doc: "where the view leads, false when it isn't available yet"

  defp view_link(%{patch: false} = assigns) do
    ~H"""
    <span
      id={@id}
      aria-disabled="true"
      class="inline-flex min-h-target-min items-center gap-2 rounded-control px-3 text-sm font-medium text-on-app-muted opacity-60"
    >
      {@label}<span :if={@count} data-part="count" class="font-mono text-[11px]">{@count}</span>
    </span>
    """
  end

  defp view_link(assigns) do
    ~H"""
    <.link
      id={@id}
      patch={@patch}
      aria-current={@active && "page"}
      class={[
        "relative inline-flex min-h-target-min items-center gap-2 rounded-control px-3 text-sm font-medium no-underline transition-colors duration-150",
        if(@active,
          do: "bg-app-selected text-on-app",
          else: "text-on-app-muted hover:bg-app-selected hover:text-on-app"
        )
      ]}
    >
      {@label}<span
        :if={@count}
        data-part="count"
        class={[
          "font-mono text-[11px]",
          @active && "rounded-pill bg-accent px-[7px] py-0.5 text-ink"
        ]}
      >{@count}</span><span
        :if={@active}
        data-part="current-bar"
        aria-hidden="true"
        class="absolute inset-x-2 bottom-0 h-[3px] rounded-pill bg-accent"
      ></span>
    </.link>
    """
  end

  attr :id, :string, required: true
  attr :rows, :any, required: true
  attr :shown, :integer, required: true
  attr :total, :integer, required: true
  attr :empty, :string, required: true

  defp phrase_list(assigns) do
    ~H"""
    <ul id={@id} phx-update="stream" class="m-0 flex list-none flex-col p-0">
      <li id={"#{@id}-empty"} class="hidden px-[18px] py-4 text-sm text-on-app-muted only:block">
        {@empty}
      </li>
      <li
        :for={{dom_id, row} <- @rows}
        id={dom_id}
        class="flex flex-col gap-1.5 border-b border-app-line px-[18px] py-3.5 last:border-b-0"
      >
        <span class="text-sm leading-snug font-medium break-words text-on-app">{row.phrase}</span>
        <span class="flex flex-wrap items-center gap-2 font-mono text-[11px] text-on-app-muted">
          {row.figures}<NicheEvidence.quick_win_pill :if={row.quick_win?} id={"#{dom_id}-quick-win"} />
        </span>
        <span :if={row.note} class="text-xs break-words text-on-app-2">{row.note}</span>
      </li>
    </ul>
    <p :if={@total > @shown} class="m-0 px-[18px] py-3.5 font-mono text-[11px] text-on-app-muted">
      Showing the first {@shown} of {@total}.
    </p>
    """
  end

  attr :run, Run, required: true

  defp not_ready(assigns) do
    ~H"""
    <div id="results-not-ready" class="flex flex-col items-start gap-3">
      <span class="text-[22px] leading-snug font-bold">The topics are still taking shape.</span>
      <p class="m-0 text-[15px] leading-normal text-on-app-muted">
        Showing the searches I collected so far. The answer and the topics will show up here when I finish sorting them.
      </p>
      <.button id="back-to-run" variant="outline" size="large" navigate={~p"/app/runs/#{@run}"}>
        Back to the research
      </.button>
    </div>
    """
  end

  defp load_results(socket) do
    %{run: run, requested: requested} = socket.assigns
    ready? = Run.results_ready?(run)
    site_pages = site_pages(run)
    summaries = run |> Niches.list_summaries() |> Enum.map(&Map.put(&1, :site_page, site_page(site_pages, &1.niche.id)))
    offered = Enum.filter(summaries, &Niche.choosable?(&1.niche))
    start_here = Recommendation.start_here(summaries)
    selected = if ready?, do: Enum.find(offered, &(&1.niche.id == requested.niche_id))
    view = shown_view(%{ready?: ready?, selected: selected, requested: requested.view})
    content = if selected, do: :detail, else: view
    answer = if ready?, do: Niches.answer(run, summaries)
    phrase_counts = Phrases.count_by_status(run)
    short_description = RunDisplay.short_description(run.description)
    {worth, skip} = Enum.split_with(offered, &(&1.recommendation != :skip))
    start_here_id = start_here && start_here.niche.id

    socket
    |> assign(
      page_title: "Results · #{short_description}",
      ready?: ready?,
      view: view,
      content: content,
      context_line: context_line(%{run: run, ready?: ready?}),
      status_line: status_line(%{run: run, ready?: ready?}),
      answer: answer,
      counts: %{niches: length(offered), kept: phrase_counts.kept, rejected: phrase_counts.rejected},
      focused: focused_niche(%{content: content, selected: selected, start_here: start_here}),
      start_here_id: start_here_id,
      runners_up: Enum.reject(worth, &(&1.niche.id == start_here_id)),
      skip_niches: skip,
      niches_on_offer: offered,
      site_report: site_report(%{content: content, run: run, scope: socket.assigns.current_scope}),
      list_limit: @list_limit
    )
    |> stream_phrases(content, summaries)
    |> assign_detail()
  end

  defp shown_view(%{ready?: false}), do: :phrases
  defp shown_view(%{selected: nil, requested: requested}), do: requested
  defp shown_view(%{selected: _niche_page}), do: :niches

  defp status_line(%{ready?: false, run: run}), do: StatusLine.sentence(run)
  defp status_line(%{ready?: true}), do: nil

  defp context_line(%{ready?: false, run: run}), do: RunDisplay.context_line(run)
  defp context_line(%{ready?: true}), do: @ready_context

  defp mode_note(%Run{mode: :existing_site}), do: RunDisplay.mode_label(:existing_site)
  defp mode_note(%Run{}), do: nil

  defp focused_niche(%{content: :detail, selected: selected}), do: selected
  defp focused_niche(%{content: content, start_here: start_here}) when content in [:answer, :niches], do: start_here
  defp focused_niche(_list_view), do: nil

  defp stream_phrases(socket, :phrases, summaries) do
    %{run: run} = socket.assigns
    names = Map.new(summaries, &{&1.niche.id, &1.niche.name})

    rows =
      run
      |> Phrases.list_for_run(%{status: :kept, limit: @list_limit})
      |> Enum.map(&kept_phrase_row(&1, %{names: names, mode: run.mode}))

    socket
    |> stream(:phrases, rows, reset: true)
    |> stream(:rejected_phrases, [], reset: true)
  end

  defp stream_phrases(socket, :rejected, _summaries) do
    rows =
      socket.assigns.run
      |> Phrases.list_for_run(%{status: :rejected, limit: @list_limit})
      |> Enum.map(&rejected_phrase_row/1)

    socket
    |> stream(:phrases, [], reset: true)
    |> stream(:rejected_phrases, rows, reset: true)
  end

  defp stream_phrases(socket, _other_content, _summaries) do
    socket
    |> stream(:phrases, [], reset: true)
    |> stream(:rejected_phrases, [], reset: true)
  end

  defp assign_detail(%{assigns: %{content: content, focused: focused}} = socket)
       when is_nil(focused) or content == :niches do
    socket
    |> assign(detail: nil, price_check: nil, competitor_page_count: 0, page_comparison: nil)
    |> stream(:niche_phrases, [], reset: true)
  end

  defp assign_detail(%{assigns: %{content: content, run: run, focused: %{niche: niche} = focused}} = socket)
       when content in [:answer, :detail] do
    detail = Niches.niche_detail(run, niche, focused.place)
    price_check = PriceChecks.get_for_niche(niche)
    rows = NicheEvidence.phrase_rows(detail, %{all?: socket.assigns.show_all_niche_phrases})

    socket
    |> assign(
      detail: detail,
      price_check: price_check,
      evidence_rows: EvidenceRows.follow_price_check(socket.assigns.evidence_rows, price_check),
      competitor_page_count: length(PriceChecks.competitor_pages(detail.first_pages)),
      page_comparison: page_comparison(%{run: run, niche: niche, price_check: price_check})
    )
    |> stream(:niche_phrases, rows, reset: true)
  end

  defp kept_phrase_row(run_phrase, %{names: names, mode: mode}) do
    %{
      id: run_phrase.id,
      phrase: run_phrase.phrase.phrase,
      figures:
        "typed #{volume_or_missing(run_phrase.metrics)} times a month · ad click price #{cpc_or_missing(run_phrase.metrics)}" <>
          position_figure(mode, run_phrase.current_position),
      quick_win?: Phrases.quick_win?(run_phrase.current_position),
      note: niche_note(Map.get(names, run_phrase.cluster_id))
    }
  end

  defp rejected_phrase_row(run_phrase) do
    %{
      id: run_phrase.id,
      phrase: run_phrase.phrase.phrase,
      figures: "typed #{volume_or_missing(run_phrase.metrics)} times a month",
      quick_win?: false,
      note: run_phrase.rejection_reason
    }
  end

  defp price_check_error(:price_check_limit_reached) do
    price_checks = Billing.offer().price_checks_per_research

    "This research's #{price_checks} #{Format.plural(price_checks, @used_price_check_forms)} used, " <>
      "so I can't check another topic"
  end

  defp price_check_error(reason), do: Map.fetch!(@price_check_errors, reason)

  defp subscribe(run) do
    Research.subscribe(run)
    PriceChecks.subscribe(run)
    if run.mode == :existing_site, do: SiteScans.subscribe(run)
  end

  defp page_comparison(%{run: %Run{mode: :existing_site} = run, niche: niche, price_check: %PriceCheck{} = price_check}),
    do: PageComparison.build(%{run: run, price_check: price_check, site: SiteScans.niche_comparison(run, niche.id)})

  defp page_comparison(%{run: run}), do: PageComparison.build(%{run: run})

  defp site_report(%{content: :answer, run: %Run{mode: :existing_site} = run, scope: scope}) do
    {:ok, report} = SiteScans.report(scope, run.id)
    report
  end

  defp site_report(_no_site_fixes_shown), do: nil

  defp site_pages(%Run{mode: :existing_site} = run), do: SiteScans.matched_pages_by_niche(run)
  defp site_pages(%Run{}), do: nil

  defp site_page(nil, _niche_id), do: :unknown

  defp site_page(site_pages, niche_id) do
    case Map.get(site_pages, niche_id) do
      [address | _more] -> address
      nil -> nil
    end
  end

  defp niche_note(nil), do: nil
  defp niche_note(niche_name), do: "Topic: #{niche_name}"

  defp view_label(view), do: Map.fetch!(@view_labels, view)

  defp requested_niche_id(%{"niche" => niche_param}) when is_binary(niche_param) do
    case Integer.parse(niche_param) do
      {niche_id, ""} -> niche_id
      _malformed -> nil
    end
  end

  defp requested_niche_id(_missing), do: nil

  defp reload_run(%{assigns: %{current_scope: scope, run: run}} = socket) do
    case Research.get_run(scope, run.id) do
      %Run{} = updated_run -> socket |> assign(:run, updated_run) |> load_results()
      nil -> redirect_not_found(socket)
    end
  end

  defp redirect_not_found(socket) do
    socket
    |> put_flash(:error, @not_found_message)
    |> push_navigate(to: ~p"/app/runs")
  end

  defp volume_or_missing(nil), do: Figures.missing()
  defp volume_or_missing(%{search_volume: volume}), do: Figures.integer_or_missing(volume)

  defp cpc_or_missing(nil), do: Figures.missing()
  defp cpc_or_missing(%{cpc: nil}), do: Figures.missing()
  defp cpc_or_missing(%{cpc: cpc, currency: currency}), do: Format.money(cpc, currency)

  defp position_figure(:existing_site, position), do: " · your site's position #{Figures.position_or_missing(position)}"
  defp position_figure(_mode, _position), do: ""
end
