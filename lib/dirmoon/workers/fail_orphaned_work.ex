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
  alias Dirmoon.PriceChecks
  alias Dirmoon.Research
  alias Dirmoon.Research.Steps
  alias Dirmoon.SiteScans

  @step_reason "The research was interrupted and couldn't finish this step. Try again."
  @brief_reason "The research was interrupted while writing this page plan. Try again."
  @site_scan_reason "My reading of the site was interrupted on my side before it finished."
  @price_check_reason "The check was interrupted before it finished. Try again."

  @impl Oban.Worker
  def perform(_job) do
    @step_reason
    |> Research.fail_orphaned_runs()
    |> Enum.reject(&Steps.auto_chained?(&1.step_number))
    |> Enum.each(&Pages.fail_writing_pages(&1.run_id, @brief_reason))

    SiteScans.fail_orphaned(@site_scan_reason)
    PriceChecks.fail_orphaned(@price_check_reason)
  end

  @impl Oban.Worker
  def timeout(_job), do: to_timeout(minute: 1)
end
