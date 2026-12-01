defmodule Dirmoon.Repo.Migrations.AddIndexesForUnfinishedWork do
  use Ecto.Migration

  # `FailOrphanedWork` asks every minute for the runs, site scans and price
  # checks still in progress, ordered by id. Each partial index holds only
  # those few rows, so the sweep never reads the whole table.
  def change do
    create index(:research_runs, [:id],
             where: "status = 'running'",
             name: :research_runs_running_index
           )

    create index(:site_scans, [:id],
             where: "status = 'scanning'",
             name: :site_scans_scanning_index
           )

    create index(:price_checks, [:id],
             where: "status = 'checking'",
             name: :price_checks_checking_index
           )
  end
end
