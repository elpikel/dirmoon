defmodule Dirmoon.Repo.Migrations.AddWelcomeEmails do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :welcome_emails_agreed_at, :utc_datetime
      add :welcome_emails_stopped_at, :utc_datetime
    end

    create table(:welcome_email_deliveries) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :kind, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:welcome_email_deliveries, [:user_id, :kind])
  end
end
