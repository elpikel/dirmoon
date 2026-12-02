defmodule Dirmoon.Repo.Migrations.DropSubscriptions do
  use Ecto.Migration

  def up do
    drop table(:subscriptions)
  end

  def down do
    create table(:subscriptions) do
      add :account_id, references(:accounts, on_delete: :delete_all), null: false
      add :stripe_subscription_id, :string, null: false
      add :status, :string, null: false
      add :current_period_start, :utc_datetime
      add :current_period_end, :utc_datetime
      add :ends_at, :utc_datetime
      add :stripe_updated_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:subscriptions, [:account_id])
    create unique_index(:subscriptions, [:stripe_subscription_id])
  end
end
