defmodule Dirmoon.Repo.Migrations.RenameScoreNichesWorker do
  use Ecto.Migration

  def change do
    execute(
      "UPDATE oban_jobs SET worker = 'Dirmoon.Workers.RecommendNiches' WHERE worker = 'Dirmoon.Workers.ScoreNiches'",
      "UPDATE oban_jobs SET worker = 'Dirmoon.Workers.ScoreNiches' WHERE worker = 'Dirmoon.Workers.RecommendNiches'"
    )
  end
end
