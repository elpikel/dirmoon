defmodule Dirmoon.Research do
  @moduledoc """
  Research Runs: starting, stopping and resuming them, reading them with their
  Steps, their API Cost, and live updates over PubSub.

  Every function that reads or changes a run by id takes the `Scope` and only
  sees the Scope's Account's runs (ADR-0001); a foreign id is not found.

  Subscribers to a run (`subscribe/1`) receive `{:run_updated, run_id}` when
  the run or one of its Steps changes status,
  `{:step_progress, run_id, step_number}` when a running Step stored its
  progress (`report_progress/3`), and `{:run_progress, run_id, progress}`
  from `broadcast_progress/2`.
  """

  import Ecto.Query

  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Billing
  alias Dirmoon.Billing.Allowance
  alias Dirmoon.LiveJobs
  alias Dirmoon.Markets
  alias Dirmoon.Repo
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Ledger
  alias Dirmoon.Research.Pipeline
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.Steps
  alias Dirmoon.SiteScans

  @list_limit 50
  @id_range 1..9_223_372_036_854_775_807
  @cancellable_job_states ~w(available scheduled retryable)
  @step_workers Enum.map(Steps.all(), & &1.worker)
  @progress_interval_seconds 1
  @typical_sample_size 20

  @doc """
  A changeset of a new run's input, for the form. The chosen country and
  language must be in the stored Market lists (`Dirmoon.Markets`); the run
  takes their location code and names from there.
  """
  def change_run(%Scope{} = scope, attrs \\ %{}) do
    changeset =
      scope
      |> new_run()
      |> Run.changeset(attrs)

    market =
      Markets.find_market(%{
        country_code: Ecto.Changeset.get_field(changeset, :country_code),
        language_code: Ecto.Changeset.get_field(changeset, :language_code)
      })

    Run.put_market(changeset, market)
  end

  @doc """
  Starts a run in the Scope's Account: the run, running, with its eight Steps
  waiting, Step 1 enqueued and, for an Existing Site run, its Site Scan
  started (`Dirmoon.SiteScans.start/1`), all in one transaction.

  `ledger_entries:` lists requests paid for this research before the run
  existed (the draft of its description, `Dirmoon.SiteScans.Description`),
  each `%{service:, operation:, request:, response:, cost:}`; they are
  recorded on the run in the same transaction (`Ledger.record/2`), so its API
  Cost includes them. They come from the server's own state, never from the
  form's params.

  `options[:city]` is the city the typed name was checked to mean
  (`Dirmoon.Markets.cities_named/1`), `%{location_code:, name:}`: the run
  keeps that name and location code in place of the typed text, so Step 3
  never has to guess which city was meant. It comes from the server's own
  lookup, never from the form's params; without it the typed city is kept
  and Step 3 resolves it.

  The form is checked first, so a rejected run returns `{:error, changeset}`
  and spends nothing. A valid one spends a research
  (`Dirmoon.Billing.spend_research/1`, which locks the Account's row) and
  the run keeps the Allowance it spent; with none left nothing is stored and
  it returns `{:error, :no_researches_left}`.
  """
  def start_run(%Scope{} = scope, attrs, options \\ []) do
    ledger_entries = Keyword.get(options, :ledger_entries, [])

    changeset = scope |> change_run(attrs) |> put_city(Keyword.get(options, :city))

    Repo.transact(fn ->
      with {:ok, _valid_run} <- Ecto.Changeset.apply_action(changeset, :insert),
           {:ok, allowance} <- Billing.spend_research(scope),
           {:ok, run} <- changeset |> Ecto.Changeset.put_change(:allowance_id, allowance_id(allowance)) |> Repo.insert() do
        insert_waiting_steps(run)
        Enum.each(ledger_entries, &(:ok = Ledger.record(run, &1)))
        :ok = Pipeline.advance(run)
        start_site_scan(run)
        {:ok, run}
      end
    end)
  end

  # A run for the whole world has no city, whatever was checked.
  defp put_city(changeset, %{location_code: location_code, name: name})
       when is_integer(location_code) and is_binary(name) do
    case Ecto.Changeset.get_field(changeset, :country_code) do
      nil -> changeset
      _country_code -> Ecto.Changeset.change(changeset, city: name, city_location_code: location_code)
    end
  end

  defp put_city(changeset, nil), do: changeset

  @doc """
  The Scope's Account's run with the given id, its Steps in order, or nil.
  An id that isn't a whole number in the database's id range is not found.
  """
  def get_run(%Scope{} = scope, id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, run_id} when run_id in @id_range ->
        scope
        |> account_runs_query()
        |> where([run: run], run.id == ^run_id)
        |> preload(steps: ^RunStep.ordered_by_number())
        |> Repo.one()

      _not_an_id ->
        nil
    end
  end

  @doc """
  The Scope's Account's latest `count` runs (#{@list_limit} by default),
  newest first, each with its Steps in order (so `Run.results_ready?/1` can
  be asked of it).
  """
  def list_runs(%Scope{} = scope, count \\ @list_limit) when is_integer(count) and count > 0 do
    scope
    |> account_runs_query()
    |> order_by([run: run], desc: run.inserted_at, desc: run.id)
    |> limit(^count)
    |> preload(steps: ^RunStep.ordered_by_number())
    |> Repo.all()
  end

  @doc """
  Stops a running run and cancels its jobs that haven't started. Takes the
  run lock (`lock_run!/1`) first and checks the status on the locked row.

  Returns `{:error, :not_found}` for an id outside the Scope's Account and
  `{:error, :not_running}` for a run that isn't running.
  """
  def stop_run(%Scope{} = scope, id) do
    with {:ok, run} <- fetch_run(scope, id),
         {:ok, stopped_run} <- Repo.transact(fn -> stop_locked(run) end) do
      broadcast_run_updated(stopped_run)
      {:ok, stopped_run}
    end
  end

  @doc """
  Resumes a stopped or failed run: failed and interrupted Steps wait again,
  the run is running, and the first Step that isn't done or skipped is
  enqueued. Steps already done or skipped are not run again. A Step 8 the
  User asked for that was queued or interrupted is enqueued again; one that
  failed is not (its page was marked failed), and the run settles. Takes the
  run lock (`lock_run!/1`) first and checks the status on the locked row.

  Returns `{:error, :not_found}` for an id outside the Scope's Account and
  `{:error, :not_resumable}` for a run that isn't stopped or failed.
  """
  def resume_run(%Scope{} = scope, id) do
    with {:ok, run} <- fetch_run(scope, id),
         {:ok, resumed_run} <- Repo.transact(fn -> resume_locked(run) end) do
      broadcast_run_updated(resumed_run)
      {:ok, resumed_run}
    end
  end

  @doc """
  Fails every running run that no Step job will move on any more: no job
  of a Step worker for the run is still to run or running
  (`Dirmoon.LiveJobs.any?/2`). That happens when a restart or deploy left
  the job `executing` and `Oban.Lifeline` discarded it at its last attempt,
  when Oban killed it on its last attempt, or when it was cancelled or
  deleted. A running run always has such a job otherwise: each Step's job
  enqueues the next one before it ends.

  The Step it was at (the one at work or queued, else the first of Steps
  1–7 not done or skipped) becomes `failed` with `reason`, and the run
  `failed`, as when a Step fails on its last attempt, so the owner resumes
  it from the run screen. A run with no such Step (Steps 1–7 finished,
  none queued) settles as `Dirmoon.Research.Pipeline.advance/1` does.
  The running runs are locked (`FOR NO KEY UPDATE`, which holds off
  `lock_run!/1` but not the rows a Step job inserts) while their jobs are
  looked up and they change, so a stop, resume or Niche choice in between
  waits; subscribers are told after it commits.

  Returns the failed Steps as `%{run_id:, step_number:}`.
  """
  def fail_orphaned_runs(reason) when is_binary(reason) do
    {:ok, outcomes} =
      Repo.transact(fn ->
        orphaned_runs =
          Run
          |> from(as: :run)
          |> where([run: run], run.status == ^:running)
          |> order_by([run: run], asc: run.id)
          |> lock("FOR NO KEY UPDATE")
          |> Repo.all()
          |> Enum.reject(&step_job_live?/1)
          |> Repo.preload(steps: RunStep.ordered_by_number())

        {:ok, Enum.map(orphaned_runs, &fail_interrupted_step(&1, reason))}
      end)

    Enum.flat_map(outcomes, &announce_orphan_outcome/1)
  end

  @doc """
  The run's API Cost in USD: the sum of its recorded paid requests. No
  screen shows it; the owner reads it from the console:

      bin/dirmoon rpc 'IO.inspect(Dirmoon.Research.run_cost(Dirmoon.Repo.get!(Dirmoon.Research.Run, RUN_ID)))'
  """
  def run_cost(%Run{id: run_id}) do
    ApiRequest
    |> from(as: :api_request)
    |> where([api_request: api_request], api_request.run_id == ^run_id)
    |> select([api_request: api_request], coalesce(sum(api_request.cost), 0))
    |> Repo.one()
  end

  @doc """
  Whether the run is running now, read from the database, so a Step working
  through a long list sees a stop that happened since it loaded the run.
  """
  def running?(%Run{id: run_id}) do
    Run
    |> from(as: :run)
    |> where([run: run], run.id == ^run_id and run.status == ^:running)
    |> Repo.exists?()
  end

  @doc """
  Whether no Step of the run is at work or waiting for its job, read from the
  database: the run isn't running and none of its Steps is `:queued` or
  `:running` (`RunStep.in_progress?/1`). The precondition for starting a
  user-triggered Step (`Pipeline.start_step/2`): a stopped run whose Step 8
  is still queued must be resumed first, so one Step never runs
  underneath another.
  """
  def idle?(%Run{id: run_id}) do
    Run
    |> from(as: :run)
    |> where([run: run], run.id == ^run_id and run.status != ^:running)
    |> where(not exists(subquery(in_progress_steps_query())))
    |> Repo.exists?()
  end

  @doc """
  Locks the run's row `FOR UPDATE` and returns the locked `%Run{}`, read
  fresh, with its Steps in order (read after the lock). Must be called inside a transaction; the lock holds until it
  commits. Raises `Ecto.NoResultsError` for a missing id. Takes an id
  already resolved through the Scope or a pipeline job, never from params.
  """
  def lock_run!(run_id) do
    Run
    |> from(as: :run)
    |> where([run: run], run.id == ^run_id)
    |> lock("FOR UPDATE")
    |> Repo.one!()
    |> Repo.preload(steps: RunStep.ordered_by_number())
  end

  @doc """
  The stored output of the run's Step with the given number: `{:ok, output}`,
  or `:error` when that Step has no output. This is how a Step reads an
  earlier Step's output.
  """
  def step_output(%Run{id: run_id}, number) do
    RunStep
    |> from(as: :run_step)
    |> where([run_step: run_step], run_step.run_id == ^run_id and run_step.number == ^number)
    |> select([run_step: run_step], run_step.output)
    |> Repo.one()
    |> case do
      nil -> :error
      output -> {:ok, output}
    end
  end

  @doc """
  Stores the keyword API's location code for the run's city, once it is
  resolved. Never cast from params: only the Volumes Step sets it.
  """
  def put_city_location(%Run{} = run, city_location_code) when is_integer(city_location_code) do
    run
    |> Ecto.Changeset.change(city_location_code: city_location_code)
    |> Repo.update()
  end

  @doc """
  Subscribes the caller to a run's updates. Takes a run already resolved
  through the Scope (`get_run/2`).
  """
  def subscribe(%Run{} = run) do
    Phoenix.PubSub.subscribe(Dirmoon.PubSub, topic(run))
  end

  @doc """
  Stores how far the run's running Step `step_number` has got, so the run
  screen shows it live and after a reload, and tells subscribers
  (`{:step_progress, run_id, step_number}`) when it stored something. `progress` is
  `%{total: integer}` for one long call on an input of that size, or
  `%{done: integer, total: integer}` for countable work, with an optional
  `place:` string naming where the Step is counting.

  It writes only when something worth showing changed, at most about once
  a second while `done` climbs: always for a first report,
  a new `total` or `place`, or the last item (`done == total`), and never
  when `done` is lower than the stored one, so a retried attempt replaying
  what it already has doesn't move the bar back. A Step that isn't
  running stores nothing. Returns `:ok`.
  """
  def report_progress(%Run{id: run_id} = run, step_number, %{total: total} = progress)
      when is_integer(step_number) and is_integer(total) and total >= 0 do
    reported = %{done: Map.get(progress, :done), total: total, place: Map.get(progress, :place)}
    now = DateTime.utc_now(:second)

    {stored_count, _rows} =
      RunStep
      |> from(as: :run_step)
      |> where([run_step: run_step], run_step.run_id == ^run_id and run_step.number == ^step_number)
      |> where([run_step: run_step], run_step.status == ^:running)
      |> where_progress_worth_storing(reported, DateTime.shift(now, second: -@progress_interval_seconds))
      |> Repo.update_all(set: [progress: stored_progress(reported), updated_at: now])

    if stored_count > 0 do
      Phoenix.PubSub.broadcast(Dirmoon.PubSub, topic(run), {:step_progress, run_id, step_number})
    end

    :ok
  end

  @doc """
  How long Step `step_number` usually takes, in whole seconds: the median
  of `finished_at - started_at` over the latest #{@typical_sample_size} Steps with that
  number that finished `:done`, across all runs, or `nil` when none has.
  Only the duration leaves the query, nothing about whose runs they were.
  One query on the `(number, finished_at)` index of done Steps.
  """
  def typical_step_seconds(step_number) when is_integer(step_number) do
    recent_durations =
      RunStep
      |> from(as: :run_step)
      |> where([run_step: run_step], run_step.number == ^step_number and run_step.status == ^:done)
      |> where([run_step: run_step], not is_nil(run_step.started_at) and not is_nil(run_step.finished_at))
      |> order_by([run_step: run_step], desc: run_step.finished_at)
      |> limit(@typical_sample_size)
      |> select([run_step: run_step], %{
        seconds: fragment("extract(epoch from ? - ?)::float8", run_step.finished_at, run_step.started_at)
      })

    recent_durations
    |> subquery()
    |> from(as: :recent)
    |> select([recent: recent], fragment("percentile_cont(0.5) WITHIN GROUP (ORDER BY ?)", recent.seconds))
    |> Repo.one()
    |> whole_seconds()
  end

  @doc """
  Tells subscribers about a Step's progress: `{:run_progress, run_id, progress}`.
  """
  def broadcast_progress(run_or_id, progress) when is_map(progress) do
    Phoenix.PubSub.broadcast(Dirmoon.PubSub, topic(run_or_id), {:run_progress, run_id(run_or_id), progress})
  end

  @doc """
  Tells subscribers that the run or one of its Steps changed status:
  `{:run_updated, run_id}`.
  """
  def broadcast_run_updated(run_or_id) do
    Phoenix.PubSub.broadcast(Dirmoon.PubSub, topic(run_or_id), {:run_updated, run_id(run_or_id)})
  end

  defp where_progress_worth_storing(query, %{done: done, total: total, place: place}, quiet_since) do
    where(
      query,
      [run_step: run_step],
      is_nil(run_step.progress) or
        fragment("(?->>'total')::bigint IS DISTINCT FROM ?", run_step.progress, type(^total, :integer)) or
        fragment("?->>'place' IS DISTINCT FROM ?", run_step.progress, type(^place, :string)) or
        (fragment("coalesce((?->>'done')::bigint, -1) < ?", run_step.progress, type(^done, :integer)) and
           (^(done == total) or run_step.updated_at <= ^quiet_since))
    )
  end

  defp whole_seconds(nil), do: nil
  defp whole_seconds(seconds), do: max(round(seconds), 1)

  defp stored_progress(progress) do
    for {key, value} <- progress, not is_nil(value), into: %{}, do: {Atom.to_string(key), value}
  end

  defp new_run(%Scope{account: account}) do
    %Run{account_id: account.id, status: :running}
  end

  defp allowance_id(%Allowance{id: allowance_id}), do: allowance_id
  defp allowance_id(nil), do: nil

  defp account_runs_query(%Scope{account: account}) do
    Run
    |> from(as: :run)
    |> where([run: run], run.account_id == ^account.id)
  end

  defp in_progress_steps_query do
    RunStep
    |> from(as: :run_step)
    |> where([run_step: run_step], run_step.run_id == parent_as(:run).id)
    |> where([run_step: run_step], run_step.status in ^RunStep.in_progress_statuses())
  end

  defp fetch_run(scope, id) do
    case get_run(scope, id) do
      %Run{} = run -> {:ok, run}
      nil -> {:error, :not_found}
    end
  end

  defp ensure_status(%Run{status: status}, allowed_statuses, error) do
    if status in allowed_statuses, do: :ok, else: {:error, error}
  end

  defp insert_waiting_steps(run) do
    now = DateTime.utc_now(:second)

    steps =
      Enum.map(Steps.numbers(), fn number ->
        %{run_id: run.id, number: number, status: :waiting, inserted_at: now, updated_at: now}
      end)

    Repo.insert_all(RunStep, steps)
  end

  defp start_site_scan(%Run{mode: :existing_site} = run), do: {:ok, _site_scan} = SiteScans.start(run)
  defp start_site_scan(%Run{mode: :new_idea}), do: :ok

  defp stop_locked(%Run{id: run_id}) do
    locked_run = lock_run!(run_id)

    with :ok <- ensure_status(locked_run, [:running], :not_running) do
      stop_and_cancel_jobs(locked_run)
    end
  end

  defp resume_locked(%Run{id: run_id}) do
    locked_run = lock_run!(run_id)

    with :ok <- ensure_status(locked_run, [:stopped, :failed], :not_resumable) do
      resume(locked_run)
    end
  end

  defp stop_and_cancel_jobs(run) do
    stopped_run =
      run
      |> Ecto.Changeset.change(status: :stopped)
      |> Repo.update!()
      |> Repo.preload(steps: RunStep.ordered_by_number())

    Oban.Job
    |> from(as: :job)
    |> where([job: job], job.state in @cancellable_job_states)
    |> where([job: job], fragment("? @> ?", job.args, type(^%{run_id: run.id}, :map)))
    |> Oban.cancel_all_jobs()

    {:ok, stopped_run}
  end

  defp resume(run) do
    :ok = Pipeline.resume(run)

    {:ok, run |> Repo.reload!() |> Repo.preload(steps: RunStep.ordered_by_number())}
  end

  defp step_job_live?(%Run{id: run_id}), do: LiveJobs.any?(@step_workers, %{run_id: run_id})

  defp fail_interrupted_step(%Run{steps: steps} = run, reason) do
    case Enum.find(steps, &RunStep.in_progress?/1) ||
           Enum.find(steps, &(Steps.auto_chained?(&1.number) and not RunStep.finished?(&1))) do
      nil ->
        %{run: run, failed_step: nil}

      %RunStep{} = step ->
        run |> Ecto.Changeset.change(status: :failed) |> Repo.update!()
        %{run: run, failed_step: step |> RunStep.fail_changeset(reason) |> Repo.update!()}
    end
  end

  defp announce_orphan_outcome(%{run: run, failed_step: nil}) do
    :ok = Pipeline.advance(run)
    []
  end

  defp announce_orphan_outcome(%{run: run, failed_step: %RunStep{number: number}}) do
    broadcast_run_updated(run)
    [%{run_id: run.id, step_number: number}]
  end

  defp topic(run_or_id), do: "run:#{run_id(run_or_id)}"

  defp run_id(%Run{id: run_id}), do: run_id
  defp run_id(run_id), do: run_id
end
