defmodule DirmoonWeb.RunLive do
  @moduledoc """
  Screen 2, Research in progress (`/app/runs/:id`), in the app shell: the
  run's seven Steps on the left (Step 8, the Brief, is never shown), the running Step's detail on the right with
  the actions at its bottom, the status sentence in the status row, stop
  and resume. Updates live from the run's PubSub topic and goes to the
  results once Step 7 finishes. An Existing Site run also says in one line
  where its Site Scan stands, with a link to "Your site" (`DirmoonWeb.SiteScanLive`), updated from the scan's topic. See
  `docs/design/README.md` section 8.3 and `docs/design/reference/run.html`.
  """
  use DirmoonWeb, :live_view

  alias Dirmoon.Format
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Grouping
  alias Dirmoon.PlainFailure
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.StatusLine
  alias Dirmoon.Research.Steps
  alias Dirmoon.SiteScans
  alias Dirmoon.WebPage.HostName
  alias DirmoonWeb.RunDisplay
  alias DirmoonWeb.SiteScanAdvice
  alias DirmoonWeb.StepProgress

  @competition_step Steps.number!(:competition)
  @filter_and_group_step Steps.number!(:filter_and_group)
  @phrase_forms %{one: "search", other: "searches"}
  @checked_phrases_limit 8
  @not_found_message "Research not found"
  @step_not_finished "This step didn't finish."

  @step_hints %{
    seeds: "I guess what customers might type into Google, and the questions they ask",
    expansion: "I look up what people really type into Google, starting from those ideas",
    volumes: "How many times a month people type each search, and what businesses pay Google for one ad click",
    filter_and_group:
      "I leave out searches that aren't about the business and put the rest together by what people look for",
    competition: "Who is in the first 10 results Google shows for the searches people type most",
    current_positions: "Where your site already shows up on Google",
    recommendations:
      "For everything people look for, I check two things: do enough people search for it, and can you get into the first 10 results Google shows"
  }

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      active={:runs}
      context={@context_line}
      note={RunDisplay.mode_label(@run.mode)}
    >
      <:status><span id="run-status-line">{@status_line}</span></:status>
      <section id="run" class="flex grow flex-col min-[1080px]:flex-row">
        <h1 class="sr-only">Research: {@short_description}</h1>
        <ol
          id="run-steps"
          class="m-0 min-w-0 list-none border-app-line p-0 min-[1080px]:w-[min(42%,460px)] min-[1080px]:flex-none min-[1080px]:border-r max-[1079px]:border-b"
        >
          <li
            :for={step <- @step_rows}
            id={"step-#{step.number}"}
            data-status={step.status}
            class={[
              "flex items-center gap-3.5 border-b border-app-line px-5 py-[15px] last:border-b-0",
              step.status == :running && "bg-app-raised"
            ]}
          >
            <span class={[
              "font-mono text-[11px]",
              if(step.status == :running, do: "text-on-app", else: "text-on-app-muted")
            ]}>
              {step.label_number}
            </span>
            <span class="flex min-w-0 flex-auto flex-col gap-[3px]">
              <span class={["text-sm", step_name_class(step.status)]}>{step.name}</span>
              <span
                :if={step.summary}
                id={"step-#{step.number}-summary"}
                class={[
                  "text-xs",
                  if(step.status == :running, do: "text-on-app-2", else: "text-on-app-muted")
                ]}
              >
                {step.summary}
              </span>
              <span
                :if={step.status == :failed}
                id={"step-#{step.number}-error"}
                class="text-xs text-app-warn"
              >
                {step_failure_line(step.error)}
              </span>
            </span>
            <.step_status id={"step-#{step.number}-status"} status={step.status} />
          </li>
        </ol>

        <div
          id="run-detail"
          class="flex min-w-0 grow flex-col gap-[22px] px-7 pt-6 pb-7 max-sm:px-5"
        >
          <.competition_detail
            :if={@detail == :competition}
            step={@current_step}
            checked_phrases={@streams.checked_phrases}
          />
          <.step_detail :if={@detail == :step} step={@current_step} />
          <.found_niches :if={@detail in [:step, :competition]} niches={@found_niches} />
          <.state_detail
            :if={@detail == :state}
            run={@run}
            step={@current_step}
            results_path={@results_path}
          />

          <p
            :if={@site_scan}
            id="run-site-scan"
            class="m-0 flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 text-sm leading-normal break-words text-on-app-2"
          >
            <span>{SiteScanAdvice.progress_line(@site_scan, HostName.to_unicode(@run.domain))}</span>
            <.link
              id="run-site-scan-link"
              navigate={~p"/app/runs/#{@run}/site"}
              class="inline-flex min-h-target-min items-center font-medium text-app-good underline underline-offset-4"
            >
              Your site
            </.link>
          </p>

          <div class="mt-auto flex flex-wrap items-center gap-2.5">
            <.button
              :if={@run.status == :running}
              id="stop-run"
              variant="outline"
              size="large"
              phx-click="stop"
              phx-disable-with="Stopping…"
            >
              Stop
            </.button>
            <.button
              :if={@failed_for_good?}
              id="start-new-research"
              variant="lime"
              size="large"
              navigate={~p"/app/research/new"}
            >
              Start a new research
            </.button>
            <.button
              :if={@run.status in [:stopped, :failed] and not @failed_for_good?}
              id="resume-run"
              variant="lime"
              size="large"
              phx-click="resume"
              phx-disable-with="Resuming…"
            >
              Resume
            </.button>
          </div>
        </div>
      </section>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".Activities">
        export default {
          mounted() {
            this.activities = Array.from(this.el.querySelectorAll("li"), (item) => item.textContent.trim())
            this.shown = this.el.querySelector("[data-part=shown]")
            this.index = 0
            this.timer = setInterval(() => this.next(), 4000)
          },
          destroyed() {
            clearInterval(this.timer)
          },
          next() {
            this.index = (this.index + 1) % this.activities.length
            const text = this.activities[this.index]
            if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
              this.shown.textContent = text
              return
            }
            this.shown.style.opacity = "0"
            setTimeout(() => {
              this.shown.textContent = text
              this.shown.style.opacity = "1"
            }, 300)
          }
        }
      </script>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".Elapsed">
        const twoDigits = (number) => String(number).padStart(2, "0")

        const elapsed = (seconds) => {
          if (seconds < 60) return `${seconds} s`
          if (seconds < 3600) return `${Math.floor(seconds / 60)} min ${twoDigits(seconds % 60)} s`
          return `${Math.floor(seconds / 3600)} h ${twoDigits(Math.floor((seconds % 3600) / 60))} min`
        }

        export default {
          mounted() {
            this.tick()
            this.timer = setInterval(() => this.tick(), 1000)
          },
          destroyed() {
            clearInterval(this.timer)
          },
          tick() {
            const { startedAt, typicalSeconds, usual, overrun, cap } = this.el.dataset
            const started = Date.parse(startedAt)
            if (Number.isNaN(started)) return
            const seconds = Math.max(0, Math.floor((Date.now() - started) / 1000))
            const soFar = `${elapsed(seconds)} so far`
            const timing = this.el.querySelector("[data-part=timing]") || this.el
            const typical = Number(typicalSeconds)

            if (!typical) {
              timing.textContent = soFar
              return
            }

            timing.textContent = `${seconds > typical ? overrun : usual} · ${soFar}`
            const percent = Math.min(Math.floor((seconds * 100) / typical), Number(cap))
            const bar = this.el.querySelector("[role=progressbar]")
            const fill = this.el.querySelector("[data-part=fill]")
            if (bar) bar.setAttribute("aria-valuenow", percent)
            if (fill) fill.style.width = `${percent}%`
          }
        }
      </script>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Research.get_run(socket.assigns.current_scope, id) do
      %Run{} = run ->
        if connected?(socket) do
          Research.subscribe(run)
          SiteScans.subscribe(run)
        end

        {:ok,
         socket
         |> assign(site_scan: SiteScans.status_of(run))
         |> stream_configure(:checked_phrases, dom_id: &"checked-phrase-#{&1.keyword_id}")
         |> stream(:checked_phrases, [])
         |> assign_run(run)}

      nil ->
        {:ok, redirect_not_found(socket)}
    end
  end

  @impl true
  def handle_info({:run_updated, _run_id}, socket) do
    {:noreply, reload_run(socket)}
  end

  def handle_info({:step_progress, _run_id, _step_number}, socket) do
    {:noreply, reload_run(socket)}
  end

  def handle_info({:run_progress, _run_id, %{step: @competition_step} = progress}, socket) do
    entry = Map.take(progress, [:keyword_id, :phrase, :holders, :verdict])

    {:noreply,
     socket
     |> stream_delete(:checked_phrases, entry)
     |> stream_insert(:checked_phrases, entry, at: 0, limit: @checked_phrases_limit)}
  end

  def handle_info({:run_progress, _run_id, _other_step_progress}, socket) do
    {:noreply, socket}
  end

  def handle_info({:site_scan_updated, _run_id}, socket) do
    {:noreply, assign(socket, :site_scan, SiteScans.status_of(socket.assigns.run))}
  end

  @impl true
  def handle_event("stop", _params, socket) do
    socket.assigns.current_scope
    |> Research.stop_run(socket.assigns.run.id)
    |> after_run_action(socket, "The research is no longer running.")
  end

  def handle_event("resume", _params, socket) do
    socket.assigns.current_scope
    |> Research.resume_run(socket.assigns.run.id)
    |> after_run_action(socket, "This research can't be resumed now.")
  end

  attr :id, :string, required: true
  attr :status, :atom, required: true

  defp step_status(%{status: :done} = assigns) do
    ~H"""
    <span id={@id} class="flex flex-none items-center gap-1.5 font-mono text-[11px] text-app-good">
      <.icon name="hero-check-mini" class="size-[13px]" />{RunDisplay.step_status_label(@status)}
    </span>
    """
  end

  defp step_status(%{status: :running} = assigns) do
    ~H"""
    <span
      id={@id}
      class="flex-none rounded-pill bg-accent px-[9px] py-[3px] font-mono text-[11px] text-ink"
    >
      {RunDisplay.step_status_label(@status)}
    </span>
    """
  end

  defp step_status(%{status: :failed} = assigns) do
    ~H"""
    <span id={@id} class="flex flex-none items-center gap-1.5 font-mono text-[11px] text-app-warn">
      <.icon name="hero-exclamation-triangle" class="size-[13px]" />{RunDisplay.step_status_label(
        @status
      )}
    </span>
    """
  end

  defp step_status(assigns) do
    ~H"""
    <span id={@id} class="flex-none font-mono text-[11px] text-on-app-muted">
      {RunDisplay.step_status_label(@status)}
    </span>
    """
  end

  attr :number, :integer, required: true
  attr :activities, :list, required: true

  defp step_activities(assigns) do
    ~H"""
    <span
      id={"step-#{@number}-activity"}
      phx-hook=".Activities"
      phx-update="ignore"
      class="text-2xl leading-tight font-bold tracking-[-0.02em]"
    >
      <span
        data-part="shown"
        aria-hidden="true"
        class="motion-safe:transition-opacity motion-safe:duration-300"
      >
        {hd(@activities)}
      </span>
      <ul id={"step-#{@number}-activities"} class="sr-only">
        <li :for={activity <- @activities}>{activity}</li>
      </ul>
    </span>
    """
  end

  attr :number, :integer, required: true
  attr :name, :string, required: true
  attr :progress, :map, required: true

  defp step_progress(%{progress: %{done: done}} = assigns) when is_integer(done) do
    ~H"""
    <div
      id={"step-#{@number}-progress"}
      role="progressbar"
      aria-label={"Progress: #{@name}"}
      aria-valuemin="0"
      aria-valuemax={@progress.total}
      aria-valuenow={@progress.done}
      class="mt-1 h-2 max-w-[480px] overflow-hidden rounded-pill bg-app-line"
    >
      <div
        class="h-full bg-accent transition-[width] duration-500"
        style={"width: #{StepProgress.percent(@progress)}%"}
      >
      </div>
    </div>
    """
  end

  defp step_progress(%{progress: %{started_at: %DateTime{}, typical_seconds: typical_seconds}} = assigns)
       when is_integer(typical_seconds) do
    assigns = assign(assigns, :now, DateTime.utc_now())

    ~H"""
    <div
      id={"step-#{@number}-timer"}
      phx-hook=".Elapsed"
      phx-update="ignore"
      data-started-at={DateTime.to_iso8601(@progress.started_at)}
      data-typical-seconds={@progress.typical_seconds}
      data-usual={StepProgress.usual_words(@progress.typical_seconds)}
      data-overrun={StepProgress.overrun_words()}
      data-cap={StepProgress.time_percent_cap()}
      class="mt-1 flex max-w-[480px] flex-col gap-1.5"
    >
      <span data-part="timing" class="font-mono text-[11px] text-on-app-muted">
        {StepProgress.timing(@progress, @now)}
      </span>
      <div
        id={"step-#{@number}-progress"}
        role="progressbar"
        aria-label={"Progress: #{@name}"}
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={StepProgress.time_percent(@progress, @now)}
        class="h-2 overflow-hidden rounded-pill bg-app-line"
      >
        <div
          data-part="fill"
          class="h-full bg-accent transition-[width] duration-1000 ease-linear"
          style={"width: #{StepProgress.time_percent(@progress, @now)}%"}
        >
        </div>
      </div>
    </div>
    """
  end

  defp step_progress(assigns) do
    ~H"""
    <div class="mt-1 flex max-w-[480px] flex-col gap-1.5">
      <span
        :if={@progress.started_at}
        id={"step-#{@number}-timer"}
        phx-hook=".Elapsed"
        phx-update="ignore"
        data-started-at={DateTime.to_iso8601(@progress.started_at)}
        data-part="timing"
        class="font-mono text-[11px] text-on-app-muted"
      >
        {StepProgress.timing(@progress, DateTime.utc_now())}
      </span>
      <div
        id={"step-#{@number}-progress"}
        role="progressbar"
        aria-label={"Progress: #{@name}"}
        aria-busy="true"
        class="h-2 overflow-hidden rounded-pill bg-app-line"
      >
        <div data-part="sweep" class="progress-sweep h-full rounded-pill bg-accent"></div>
      </div>
    </div>
    """
  end

  attr :niches, :list, required: true

  defp found_niches(%{niches: []} = assigns), do: ~H""

  defp found_niches(assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <span class="font-mono text-[11px] uppercase tracking-[0.08em] text-on-app-muted">
        What people look for
      </span>
      <ul
        id="found-niches"
        class="m-0 flex list-none flex-col rounded-tile border border-app-line-strong bg-app-raised p-0"
      >
        <li
          :for={niche <- @niches}
          id={"found-niche-#{niche.id}"}
          class="flex flex-wrap justify-between gap-x-4 gap-y-1 border-t border-app-line-strong px-[18px] py-3 first:border-t-0"
        >
          <span class="min-w-0 text-[15px] font-medium break-words">{niche.name}</span>
          <span class="font-mono text-[11px] text-on-app-muted">
            {phrase_count_words(niche.phrase_count)}
          </span>
        </li>
      </ul>
    </div>
    """
  end

  attr :step, :map, required: true
  attr :checked_phrases, :any, required: true

  defp competition_detail(assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <span class="font-mono text-[11px] text-on-app-muted">
        step {@step.label_number} · {@step.name}
      </span>
      <%= if @step.progress do %>
        <.step_activities number={@step.number} activities={@step.progress.activities} />
        <.step_progress number={@step.number} name={@step.name} progress={@step.progress} />
        <p
          :if={@step.progress.line}
          id={"step-#{@step.number}-count"}
          class="m-0 text-[15px] leading-normal text-on-app-2"
        >
          {@step.progress.line}
        </p>
      <% else %>
        <span class="text-2xl leading-tight font-bold tracking-[-0.02em]">
          Checking the first searches on Google
        </span>
      <% end %>
    </div>
    <div class="flex flex-col gap-2">
      <span class="font-mono text-[11px] uppercase tracking-[0.08em] text-on-app-muted">
        Recently checked
      </span>
      <ul
        id="checked-phrases"
        phx-update="stream"
        class="m-0 flex list-none flex-col rounded-tile border border-app-line-strong bg-app-raised p-0"
      >
        <li
          id="checked-phrases-empty"
          class="hidden px-[18px] py-3.5 text-sm text-on-app-muted only:block"
        >
          Waiting for the first results from Google.
        </li>
        <li
          :for={{dom_id, entry} <- @checked_phrases}
          id={dom_id}
          data-verdict={entry.verdict}
          class="flex flex-wrap justify-between gap-x-4 gap-y-1.5 border-t border-app-line-strong px-[18px] py-3.5 first:border-t-0"
        >
          <span class="text-[15px] font-medium">{entry.phrase}</span>
          <span class={["text-[13px]", RunDisplay.verdict_class(entry.verdict)]}>{entry.holders}</span>
        </li>
      </ul>
    </div>
    """
  end

  attr :step, :map, default: nil

  defp step_detail(%{step: nil} = assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <span class="text-2xl leading-tight font-bold tracking-[-0.02em]">Working on the research</span>
    </div>
    """
  end

  defp step_detail(%{step: %{progress: nil}} = assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <span class="font-mono text-[11px] text-on-app-muted">
        step {@step.label_number}
      </span>
      <span class="text-2xl leading-tight font-bold tracking-[-0.02em]">{@step.name}</span>
      <p class="m-0 text-[15px] leading-normal text-on-app-2">{@step.summary}</p>
    </div>
    """
  end

  defp step_detail(assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <span class="font-mono text-[11px] text-on-app-muted">
        step {@step.label_number} · {@step.name}
      </span>
      <.step_activities number={@step.number} activities={@step.progress.activities} />
      <.step_progress number={@step.number} name={@step.name} progress={@step.progress} />
      <p
        :if={@step.progress.line}
        id={"step-#{@step.number}-count"}
        class="m-0 text-[15px] leading-normal text-on-app-2"
      >
        {@step.progress.line}
      </p>
    </div>
    """
  end

  attr :run, Run, required: true
  attr :step, :map, default: nil
  attr :results_path, :string, required: true

  defp state_detail(%{run: %Run{status: :awaiting_choice}} = assigns) do
    ~H"""
    <div class="flex flex-col items-start gap-3">
      <span id="run-done" class="text-2xl leading-tight font-bold tracking-[-0.02em]">
        The research is done.
      </span>
      <.button id="see-results" variant="lime" size="large" navigate={@results_path}>
        See results <.icon name="hero-arrow-right" class="size-[18px]" />
      </.button>
    </div>
    """
  end

  defp state_detail(%{run: %Run{status: :failed}, step: %{status: :failed}} = assigns) do
    ~H"""
    <div class="flex flex-col gap-3">
      <span id="run-failure" class="text-2xl leading-tight font-bold tracking-[-0.02em]">
        Step {@step.displayed_number} didn't finish.
      </span>
      <p
        :if={PlainFailure.cause(@step.error)}
        id="run-failure-reason"
        class="m-0 text-[15px] leading-normal text-app-warn"
      >
        {PlainFailure.cause(@step.error)}
      </p>
      <p
        :if={PlainFailure.resume_helps?(@step.error)}
        id="run-failure-next"
        class="m-0 text-[15px] leading-normal text-on-app-2"
      >
        Resume and I'll carry on from this step; the finished steps aren't repeated.
      </p>
    </div>
    """
  end

  defp state_detail(%{step: %{number: _number}} = assigns) do
    ~H"""
    <div class="flex flex-col gap-3">
      <span class="text-2xl leading-tight font-bold tracking-[-0.02em]">Research stopped.</span>
      <p class="m-0 text-[15px] leading-normal text-on-app-2">
        Resume and I'll start from step {@step.displayed_number}. I won't repeat the steps that are done.
      </p>
    </div>
    """
  end

  defp state_detail(assigns) do
    ~H"""
    <div class="flex flex-col gap-3">
      <span class="text-2xl leading-tight font-bold tracking-[-0.02em]">Research stopped.</span>
      <p class="m-0 text-[15px] leading-normal text-on-app-2">
        Resume and I'll finish the research. I won't repeat the steps that are done.
      </p>
    </div>
    """
  end

  defp after_run_action({:ok, %Run{}}, socket, _refusal), do: {:noreply, reload_run(socket)}

  defp after_run_action({:error, _reason}, socket, refusal) do
    {:noreply, socket |> put_flash(:error, refusal) |> reload_run()}
  end

  defp reload_run(socket) do
    %{current_scope: scope, run: previous_run} = socket.assigns

    case Research.get_run(scope, previous_run.id) do
      %Run{} = run ->
        if results_just_ready?(previous_run, run) do
          path = RunDisplay.results_path(run)
          push_navigate(socket, to: path)
        else
          assign_run(socket, run)
        end

      nil ->
        redirect_not_found(socket)
    end
  end

  defp results_just_ready?(previous_run, run), do: not Run.results_ready?(previous_run) and Run.results_ready?(run)

  defp redirect_not_found(socket) do
    socket
    |> put_flash(:error, @not_found_message)
    |> push_navigate(to: ~p"/app/runs")
  end

  defp assign_run(socket, run) do
    short_description = RunDisplay.short_description(run.description)
    current_step = StatusLine.current_step(run)
    typical_seconds = typical_seconds(socket, run)
    step_rows = step_rows(run, typical_seconds)

    socket
    |> assign_found_niches(run)
    |> assign(
      typical_seconds: typical_seconds,
      page_title: "Research · #{short_description}",
      run: run,
      step_rows: step_rows,
      current_step: current_step && Enum.find(step_rows, &(&1.number == current_step.number)),
      detail: detail(run, current_step),
      failed_for_good?: failed_for_good?(run, current_step),
      short_description: short_description,
      context_line: RunDisplay.context_line(run),
      status_line: StatusLine.sentence(run),
      results_path: RunDisplay.results_path(run)
    )
  end

  defp assign_found_niches(socket, %Run{steps: steps} = run) do
    case Enum.find(steps, &(&1.number == @filter_and_group_step)) do
      %RunStep{status: :done} ->
        read_at =
          for %RunStep{number: number, finished_at: finished_at} <- steps,
              number in [@filter_and_group_step, @competition_step],
              do: finished_at

        if Map.has_key?(socket.assigns, :found_niches) and socket.assigns.found_niches_at == read_at do
          socket
        else
          assign(socket, found_niches: niches_with_phrases(run), found_niches_at: read_at)
        end

      _not_done ->
        assign(socket, found_niches: [], found_niches_at: nil)
    end
  end

  defp phrase_count_words(count), do: "#{Format.integer(count)} #{Format.plural(count, @phrase_forms)}"

  defp niches_with_phrases(run) do
    run
    |> Niches.list_for_run()
    |> Enum.filter(&(&1.status != :rejected and &1.phrase_count > 0))
  end

  defp typical_seconds(socket, %Run{steps: steps}) do
    known = Map.get(socket.assigns, :typical_seconds, %{})

    steps
    |> Enum.filter(&(&1.status == :running and not Map.has_key?(known, &1.number)))
    |> Map.new(&{&1.number, Research.typical_step_seconds(&1.number)})
    |> Map.merge(known)
  end

  defp step_rows(%Run{steps: steps} = run, typical_seconds) do
    steps_by_number = Map.new(steps, &{&1.number, &1})

    Enum.map(Steps.shown_for(run.mode), fn %{number: number, key: key, name: name} ->
      step = Map.get(steps_by_number, number, %RunStep{number: number, status: :waiting})
      progress = StepProgress.view(run, step, Map.get(typical_seconds, number))

      %{
        number: number,
        displayed_number: Steps.displayed_number(number, run.mode),
        label_number: number |> Steps.displayed_number(run.mode) |> step_label_number(),
        name: name,
        status: step.status,
        summary: step_summary(step, %{key: key, progress: progress, run: run}),
        progress: progress,
        error: step.error
      }
    end)
  end

  defp failed_for_good?(%Run{status: :failed}, %RunStep{status: :failed, error: error}),
    do: not PlainFailure.resume_helps?(error)

  defp failed_for_good?(_run, _step), do: false

  defp step_failure_line(error), do: PlainFailure.cause(error) || @step_not_finished

  defp step_summary(%RunStep{status: :running}, %{progress: %{}}), do: nil

  defp step_summary(%RunStep{number: @filter_and_group_step, status: :done}, %{run: run}), do: Grouping.done_line(run)

  defp step_summary(%RunStep{result: result}, _context) when is_binary(result), do: result
  defp step_summary(_step, %{key: key}), do: Map.fetch!(@step_hints, key)

  defp detail(%Run{status: :running}, %RunStep{number: @competition_step}), do: :competition
  defp detail(%Run{status: :running}, _step), do: :step
  defp detail(_not_running, _step), do: :state

  defp step_label_number(number), do: number |> Integer.to_string() |> String.pad_leading(2, "0")

  defp step_name_class(:running), do: "font-bold text-on-app"
  defp step_name_class(status) when status in [:waiting, :queued, :skipped], do: "font-medium text-on-app-2"
  defp step_name_class(_done_or_failed), do: "font-medium text-on-app"
end
