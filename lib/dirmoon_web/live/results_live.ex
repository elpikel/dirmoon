defmodule DirmoonWeb.ResultsLive do
  @moduledoc """
  Screen 3, Results (`/app/runs/:id/results`): one column under a row of
  views. The view lives in the URL
  (`?view=answer|topics|phrases|rejected`, the answer by default and for
  anything else, the old `niches` included): the answer view
  (`DirmoonWeb.Results.AnswerView`), every Niche on offer to compare
  (`DirmoonWeb.Results.NichesView`), all kept Phrases
  (`DirmoonWeb.Results.PhraseList`) and the Rejected Phrases
  (`DirmoonWeb.Results.LeftOut`). Once results are ready exactly one view is marked current.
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
  alias Dirmoon.Niches.Niche
  alias Dirmoon.PriceChecks
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.StatusLine
  alias Dirmoon.SiteScans
  alias DirmoonWeb.Results.AnswerView
  alias DirmoonWeb.Results.AskedAbout
  alias DirmoonWeb.Results.EvidenceRows
  alias DirmoonWeb.Results.LeftOut
  alias DirmoonWeb.Results.NicheDetail
  alias DirmoonWeb.Results.NicheEvidence
  alias DirmoonWeb.Results.NichesView
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.Results.PhraseList
  alias DirmoonWeb.Results.Report
  alias DirmoonWeb.Results.ViewTabs
  alias DirmoonWeb.RunDisplay

  @not_found_message "Research not found"
  @list_limit 500

  @ready_context "results"

  @used_price_check_forms %{one: "competitor price check is", other: "competitor price checks are"}

  @price_check_errors %{
    not_found: "Not found",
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
          <ViewTabs.tab
            id="view-answer"
            label={ViewTabs.label(:answer)}
            active={@view == :answer}
            path={@ready? && Paths.view(@run, :answer)}
          />
          <ViewTabs.tab
            id="view-niches"
            label={ViewTabs.label(:niches)}
            count={@counts.niches}
            active={@view == :niches}
            path={@ready? && Paths.view(@run, :niches)}
          />
          <ViewTabs.tab
            id="view-phrases"
            label={ViewTabs.label(:phrases)}
            count={@counts.kept}
            active={@view == :phrases}
            path={Paths.view(@run, :phrases)}
          />
          <ViewTabs.tab
            id="view-rejected"
            label={ViewTabs.label(:rejected)}
            count={@counts.left_out}
            active={@view == :rejected}
            path={@ready? && Paths.view(@run, :rejected)}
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
          {ViewTabs.label(@view)}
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
              other_niche_phrases={@streams.other_niche_phrases}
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
          <AnswerView.sources run={@run} kept={@counts.kept} rejected={@counts.left_out} />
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
            <PhraseList.list
              :if={@content == :phrases}
              id="phrases"
              rows={@streams.phrases}
              shown={min(@counts.kept, @list_limit)}
              total={@counts.kept}
              empty="No searches yet."
            />
            <LeftOut.list
              :if={@content == :rejected}
              reasons={@left_out_reasons}
              opened={@opened_left_out}
            />
          </div>
        </div>

        <NicheDetail.opened
          :if={@content == :detail}
          niche={@focused.niche}
          parent={%{path: Paths.view(@run, :niches), label: ViewTabs.label(:niches)}}
        >
          <NicheDetail.detail
            run={@run}
            summary={@focused}
            detail={@detail}
            niche_phrases={@streams.niche_phrases}
            other_niche_phrases={@streams.other_niche_phrases}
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
         |> stream_configure(:niche_phrases, dom_id: &"niche-phrases-#{&1.id}")
         |> stream_configure(:other_niche_phrases, dom_id: &"niche-phrases-#{&1.id}")}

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

  def handle_event("toggle_left_out", %{"reason" => reason}, socket) do
    opened = socket.assigns.opened_left_out

    opened =
      if MapSet.member?(opened, reason), do: MapSet.delete(opened, reason), else: MapSet.put(opened, reason)

    {:noreply, assign(socket, :opened_left_out, opened)}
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

  attr :run, Run, required: true

  defp not_ready(assigns) do
    ~H"""
    <div id="results-not-ready" class="flex flex-col items-start gap-3">
      <span class="text-[22px] leading-snug font-bold">The answer is still taking shape.</span>
      <p class="m-0 text-[15px] leading-normal text-on-app-muted">
        Showing the searches I collected so far. The answer and what people look for will show up here once the research is done.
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
    report = Report.build(run, [])
    selected = if ready?, do: Enum.find(report.niches_on_offer, &(&1.niche.id == requested.niche_id))
    view = shown_view(%{ready?: ready?, selected: selected, requested: requested.view})
    content = if selected, do: :detail, else: view
    report = Report.put_lists(report, run, report_lists(content))
    short_description = RunDisplay.short_description(run.description)

    socket
    |> assign(
      page_title: "Results · #{short_description}",
      ready?: ready?,
      view: view,
      content: content,
      context_line: context_line(%{run: run, ready?: ready?}),
      status_line: status_line(%{run: run, ready?: ready?}),
      answer: report.answer,
      counts: report.counts,
      left_out_reasons: report.left_out_reasons,
      opened_left_out: Map.get(socket.assigns, :opened_left_out, MapSet.new()),
      focused: focused_niche(%{content: content, selected: selected, start_here: report.start_here}),
      start_here_id: report.start_here_id,
      runners_up: report.runners_up,
      skip_niches: report.skip_niches,
      niches_on_offer: report.niches_on_offer,
      site_report: site_report(%{content: content, run: run, scope: socket.assigns.current_scope}),
      list_limit: @list_limit
    )
    |> stream(:phrases, report.kept_rows, reset: true)
    |> assign_detail()
  end

  defp report_lists(:phrases), do: [:kept_rows]
  defp report_lists(:rejected), do: [:left_out_reasons]
  defp report_lists(_other_content), do: []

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

  defp assign_detail(%{assigns: %{content: content, focused: focused}} = socket)
       when is_nil(focused) or content == :niches do
    socket
    |> assign(detail: nil, price_check: nil, competitor_page_count: 0, page_comparison: nil)
    |> stream(:niche_phrases, [], reset: true)
    |> stream(:other_niche_phrases, [], reset: true)
  end

  defp assign_detail(%{assigns: %{content: content, run: run, focused: focused}} = socket)
       when content in [:answer, :detail] do
    %{detail: detail, price_check: price_check} = page = Report.detail(run, focused)

    {checked_rows, other_rows} =
      detail
      |> NicheEvidence.phrase_rows(%{all?: socket.assigns.show_all_niche_phrases})
      |> Enum.split_with(& &1.checked?)

    socket
    |> assign(
      detail: detail,
      price_check: price_check,
      evidence_rows: EvidenceRows.follow_price_check(socket.assigns.evidence_rows, price_check),
      competitor_page_count: page.competitor_page_count,
      page_comparison: page.page_comparison
    )
    |> stream(:niche_phrases, checked_rows, reset: true)
    |> stream(:other_niche_phrases, other_rows, reset: true)
  end

  defp price_check_error(:price_check_limit_reached) do
    price_checks = Billing.offer().price_checks_per_research

    "This research's #{price_checks} #{Format.plural(price_checks, @used_price_check_forms)} used, " <>
      "so I can't check another one"
  end

  defp price_check_error(reason), do: Map.fetch!(@price_check_errors, reason)

  defp subscribe(run) do
    Research.subscribe(run)
    PriceChecks.subscribe(run)
    if run.mode == :existing_site, do: SiteScans.subscribe(run)
  end

  defp site_report(%{content: :answer, run: %Run{mode: :existing_site} = run, scope: scope}) do
    {:ok, report} = SiteScans.report(scope, run.id)
    report
  end

  defp site_report(_no_site_fixes_shown), do: nil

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
end
