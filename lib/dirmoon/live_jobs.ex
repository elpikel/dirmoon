defmodule Dirmoon.LiveJobs do
  @moduledoc """
  Whether work still has an Oban job that will run it: a job of one of the
  given workers, whose args hold the given args, in a state Oban counts as
  incomplete (`Oban.Job.unique_states(:incomplete)`: suspended, available,
  scheduled, executing or retryable). A job that completed, was cancelled or
  was discarded (by its worker, or by `Oban.Lifeline` after a restart left it
  `executing` with no attempts left) never runs again, and neither does one
  the Pruner deleted.

  `Dirmoon.Workers.FailOrphanedWork` uses it to find Steps, Site Scans and
  Price Checks still marked at work that nothing will ever finish.
  """

  import Ecto.Query

  alias Dirmoon.Repo

  @live_states Enum.map(Oban.Job.unique_states(:incomplete), &Atom.to_string/1)

  @doc """
  Whether a job of any of `workers` (modules) whose args contain `args`
  (for example `%{run_id: 11}`) is still to run or running.
  """
  def any?(workers, args) when is_list(workers) and is_map(args) do
    worker_names = Enum.map(workers, &Oban.Worker.to_string/1)

    Oban.Job
    |> from(as: :job)
    |> where([job: job], job.worker in ^worker_names and job.state in ^@live_states)
    |> where([job: job], fragment("? @> ?", job.args, type(^args, :map)))
    |> Repo.exists?()
  end
end
