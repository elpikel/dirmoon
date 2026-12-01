defmodule Dirmoon.Repo.Migrations.AddProgressToRunSteps do
  use Ecto.Migration

  def change do
    alter table(:run_steps) do
      add :progress, :map
    end
  end
end
