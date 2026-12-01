defmodule Dirmoon.Workers.FailOrphanedWorkTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import ExUnit.CaptureLog

  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Pages.Page
  alias Dirmoon.PriceChecks
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.SiteScans
  alias Dirmoon.SiteScans.SiteScan
  alias Dirmoon.Workers.CheckCompetition
  alias Dirmoon.Workers.CheckCompetitorPrices
  alias Dirmoon.Workers.ExpandPhrases
  alias Dirmoon.Workers.FailOrphanedWork
  alias Dirmoon.Workers.MatchSitePages
  alias Dirmoon.Workers.ScanSite
  alias Dirmoon.Workers.WriteBrief

  @step_reason "The research was interrupted and couldn't finish this step. Try again."
  @live_states ~w(available scheduled executing retryable suspended)

  test "a Step whose job a restart left executing and Lifeline discarded at its last attempt fails with a plain reason" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :running}))
    job_in_state(CheckCompetition, %{run_id: run.id}, "discarded")
    run_id = run.id
    :ok = Research.subscribe(run)

    log = capture_log(fn -> assert :ok = perform_job(FailOrphanedWork, %{}) end)

    assert log =~ "Step 5 of run #{run.id} failed: its job is gone"
    assert %Run{status: :failed} = Repo.reload!(run)
    assert %RunStep{status: :failed, error: @step_reason, finished_at: %DateTime{}} = step(run, 5)
    assert step(run, 4).status == :done
    assert_received {:run_updated, ^run_id}
  end

  test "a run whose Step job is still to run or running is left alone, a restart's job not yet rescued included" do
    for state <- @live_states do
      run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
      job_in_state(ExpandPhrases, %{run_id: run.id}, state)

      assert :ok = perform_job(FailOrphanedWork, %{})

      assert %Run{status: :running} = Repo.reload!(run)
      assert step(run, 2).status == :running
    end
  end

  test "stopped, failed and awaiting-choice runs are left alone" do
    for status <- [:stopped, :failed, :awaiting_choice] do
      run = insert(:run, status: status, steps: build_run_steps(%{1 => :done, 2 => :running}))

      assert :ok = perform_job(FailOrphanedWork, %{})

      assert Repo.reload!(run).status == status
      assert step(run, 2).status == :running
    end
  end

  @tag :capture_log
  test "a running run whose next Step's job was cancelled fails at that Step" do
    run = insert(:run, steps: build_run_steps(%{1 => :done}))
    job_in_state(ExpandPhrases, %{run_id: run.id}, "cancelled")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %Run{status: :failed} = Repo.reload!(run)
    assert %RunStep{status: :failed, error: @step_reason} = step(run, 2)
    assert step(run, 3).status == :waiting
  end

  @tag :capture_log
  test "the matching's job or another run's Step job doesn't keep a run going" do
    run =
      insert(:run, mode: :existing_site, domain: "kancelaria-testowa.example", steps: build_run_steps(%{1 => :running}))

    other_run = insert(:run, steps: build_run_steps(%{1 => :running}))
    job_in_state(MatchSitePages, %{run_id: run.id}, "scheduled")
    job_in_state(ExpandPhrases, %{run_id: other_run.id}, "executing")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %RunStep{status: :failed, error: @step_reason} = step(run, 1)
  end

  @tag :capture_log
  test "a Brief interrupted while being written fails its Step and its page with a plain reason" do
    steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps()
    run = insert(:run, steps: steps)
    page = insert(:page, run: run, niche: insert(:niche, run: run, status: :chosen), status: :writing, brief: nil)
    job_in_state(WriteBrief, %{run_id: run.id}, "discarded")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %Run{status: :failed} = Repo.reload!(run)
    assert %RunStep{status: :failed, error: @step_reason} = step(run, 8)

    assert %Page{status: :failed, error: "The research was interrupted while writing this page plan. Try again."} =
             Repo.reload!(page)
  end

  @tag :capture_log
  test "a Brief queued behind nothing, its job gone, fails the same way" do
    steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :queued) |> build_run_steps()
    run = insert(:run, steps: steps)
    page = insert(:page, run: run, niche: insert(:niche, run: run, status: :chosen), status: :writing, brief: nil)

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %RunStep{status: :failed, error: @step_reason} = step(run, 8)
    assert %Page{status: :failed} = Repo.reload!(page)
  end

  test "a running run with Steps 1–7 finished and no Step queued awaits a choice" do
    steps = 1..5 |> Map.new(&{&1, :done}) |> Map.merge(%{6 => :skipped, 7 => :done}) |> build_run_steps()
    run = insert(:run, steps: steps)

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %Run{status: :awaiting_choice} = Repo.reload!(run)
    assert step(run, 8).status == :waiting
  end

  @tag :capture_log
  test "a resumed run gets a new job for its failed Step beside the discarded one" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
    discarded = job_in_state(ExpandPhrases, %{run_id: run.id}, "discarded")
    :ok = perform_job(FailOrphanedWork, %{})

    assert {:ok, %Run{status: :running}} = Research.resume_run(scope_for(run.account), run.id)

    assert [%Oban.Job{id: new_job_id}] = all_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
    refute new_job_id == discarded.id
    assert step(run, 2).status == :waiting
  end

  test "a Site Scan whose job is gone fails with a plain reason, and the screen's topic hears of it" do
    site_scan = insert(:site_scan, status: :scanning, pages_read: 3)
    job_in_state(ScanSite, %{site_scan_id: site_scan.id}, "discarded")
    run_id = site_scan.run_id
    :ok = SiteScans.subscribe(site_scan.run)

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %SiteScan{
             status: :failed,
             error: "My reading of the site was interrupted on my side before it finished.",
             pages_read: 3
           } = Repo.reload!(site_scan)

    assert_received {:site_scan_updated, ^run_id}
  end

  test "a Site Scan with a job still to run or running, or one already done or failed, is left alone" do
    for state <- @live_states do
      site_scan = insert(:site_scan, status: :scanning)
      job_in_state(ScanSite, %{site_scan_id: site_scan.id}, state)

      assert :ok = perform_job(FailOrphanedWork, %{})

      assert Repo.reload!(site_scan).status == :scanning
    end

    done = insert(:site_scan, status: :done)
    failed = insert(:site_scan, status: :failed, error: "The site could not be opened")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert Repo.reload!(done).status == :done
    assert %SiteScan{error: "The site could not be opened"} = Repo.reload!(failed)
  end

  test "a Price Check whose job is gone fails with a plain reason, and the results' topic hears of it" do
    price_check = insert(:price_check, status: :checking)
    job_in_state(CheckCompetitorPrices, %{price_check_id: price_check.id}, "discarded")
    niche_id = price_check.cluster_id
    :ok = PriceChecks.subscribe(price_check.run)

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert %PriceCheck{status: :failed, error: "The check was interrupted before it finished. Try again."} =
             Repo.reload!(price_check)

    assert_received {:price_check_updated, ^niche_id}
  end

  test "a Price Check with a job still to run or running, or one already done or failed, is left alone" do
    for state <- @live_states do
      price_check = insert(:price_check, status: :checking)
      job_in_state(CheckCompetitorPrices, %{price_check_id: price_check.id}, state)

      assert :ok = perform_job(FailOrphanedWork, %{})

      assert Repo.reload!(price_check).status == :checking
    end

    done = insert(:price_check, status: :done)
    failed = insert(:price_check, status: :failed, error: "No OpenAI API key")

    assert :ok = perform_job(FailOrphanedWork, %{})

    assert Repo.reload!(done).status == :done
    assert %PriceCheck{error: "No OpenAI API key"} = Repo.reload!(failed)
  end

  test "the sweep runs every minute on its own queue and gives up after a minute" do
    assert {"* * * * *", FailOrphanedWork} in Keyword.fetch!(oban_config(), :cron)[:crontab]

    assert %Oban.Job{queue: "maintenance", max_attempts: 1} =
             %{} |> FailOrphanedWork.new() |> Ecto.Changeset.apply_changes()

    assert FailOrphanedWork.timeout(%Oban.Job{}) == to_timeout(minute: 1)
  end

  test "Lifeline rescues a job only after every worker's timeout has passed, so a job at work is never run twice" do
    rescue_after =
      oban_config() |> Keyword.fetch!(:lifeline) |> Keyword.fetch!(:rescue_after) |> Oban.Period.to_milliseconds()

    workers = workers()

    assert ScanSite in workers
    assert rescue_after == to_timeout(minute: 35)

    for worker <- workers do
      timeout = worker.timeout(%Oban.Job{})
      assert is_integer(timeout) and timeout < rescue_after, "#{inspect(worker)} may run past rescue_after"
    end
  end

  defp job_in_state(worker, args, state) do
    args
    |> worker.new()
    |> Oban.insert!()
    |> Ecto.Changeset.change(state: state, attempt: 3, max_attempts: 3)
    |> Repo.update!()
  end

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)

  defp scope_for(account), do: Scope.for_user(build(:user), account)

  defp oban_config, do: Application.fetch_env!(:dirmoon, Oban)

  defp workers do
    {:ok, modules} = :application.get_key(:dirmoon, :modules)

    Enum.filter(modules, fn module ->
      Code.ensure_loaded!(module)
      String.starts_with?(inspect(module), "Dirmoon.Workers.") and function_exported?(module, :perform, 1)
    end)
  end
end
