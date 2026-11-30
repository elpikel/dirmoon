defmodule Dirmoon.Repo.Migrations.DropSearchConsoleConnections do
  use Ecto.Migration

  def up do
    drop table(:search_console_connections)
  end

  def down do
    create table(:search_console_connections) do
      add :account_id, references(:accounts, on_delete: :delete_all), null: false
      add :google_email, :string, null: false
      add :encrypted_refresh_token, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:search_console_connections, [:account_id])
  end
end
