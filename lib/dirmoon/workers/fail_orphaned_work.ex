defmodule Dirmoon.Workers.FailOrphanedWork do
  @moduledoc """
  Runs every minute (Oban's cron, `config/config.exs`) and fails the work
  no job will ever finish, so no screen shows a spinner forever: a running
  run's Step (`Dirmoon.Research.fail_orphaned_runs/1`), with the page of a
  Brief it was writing (`Dirmoon.Pages.fail_writing_pages/2`, as
  `Dirmoon.Workers.WriteBrief` does on its last attempt), a Site Scan
  (`Dirmoon.SiteScans.fail_orphaned/1`) and a Price Check
  (`Dirmoon.PriceChecks.fail_orphaned/1`). Each then shows its failed
  state with the way to run it again.

  Work is orphaned when its job is gone for good: a restart or deploy left
  it `executing` and `Oban.Lifeline` discarded it at its last attempt
  (rescuing it, while attempts are left, simply runs it again), Oban killed
  it on its last attempt (`timeout/1` on each worker), or it was cancelled
  or deleted.
  """
  use Oban.Worker,
    queue: :maintenance,
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Dirmoon.Pages
  alias Dirmoon.PlainFailure
  alias Dirmoon.PriceChecks
  alias Dirmoon.Research
  alias Dirmoon.Research.Steps
  alias Dirmoon.SiteScans

  require Logger

  @brief_reason "The research was interrupted while writing this page plan. Try again."

  @impl Oban.Worker
  def perform(_job) do
    failed_steps = :step |> PlainFailure.interrupted() |> Research.fail_orphaned_runs()

    Enum.each(failed_steps, fn %{run_id: run_id, step_number: step_number} ->
      Logger.warning("Step #{step_number} of run #{run_id} failed: its job is gone (a restart, a timeout or a kill)")
    end)

    failed_steps
    |> Enum.reject(&Steps.auto_chained?(&1.step_number))
    |> Enum.each(&Pages.fail_writing_pages(&1.run_id, @brief_reason))

    SiteScans.fail_orphaned(PlainFailure.interrupted(:site_scan))
    PriceChecks.fail_orphaned(PlainFailure.interrupted(:price_check))
  end

  @impl Oban.Worker
  def timeout(_job), do: to_timeout(minute: 1)
end
