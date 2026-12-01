defmodule Dirmoon.Repo.Migrations.RemoveScoresFromClusters do
  use Ecto.Migration

  def change do
    alter table(:clusters) do
      remove :score, :decimal, precision: 4, scale: 2
      remove :score_components, :map
    end
  end
end
