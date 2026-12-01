defmodule Dirmoon.Repo.Migrations.AddDoneStepsIndexToRunSteps do
  use Ecto.Migration

  # The run screen's "usually about 2 min" reads the latest finished rows of
  # one Step number (`Research.typical_step_seconds/1`).
  def change do
    create_if_not_exists index(:run_steps, [:number, :finished_at], where: "status = 'done'")
  end
end
