defmodule Dirmoon.Repo.Migrations.RemovePriorityServicesFromResearchRuns do
  use Ecto.Migration

  def up do
    drop constraint(:research_runs, :research_runs_priority_services_at_most_five)

    alter table(:research_runs) do
      remove :priority_services
    end
  end

  def down do
    alter table(:research_runs) do
      add :priority_services, {:array, :string}, null: false, default: []
    end

    create constraint(:research_runs, :research_runs_priority_services_at_most_five,
             check: "cardinality(priority_services) <= 5"
           )
  end
end
