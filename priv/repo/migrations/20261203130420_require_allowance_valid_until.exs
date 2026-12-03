defmodule Dirmoon.Repo.Migrations.RequireAllowanceValidUntil do
  use Ecto.Migration

  # Every Allowance ends (owner, 3 Dec 2026: a research can't be kept for
  # ever). A Single Research paid while it had no end gets the months a
  # Single Research is valid for today, counted from the day it was paid.
  def up do
    months =
      :dirmoon |> Application.fetch_env!(Dirmoon.Billing) |> Keyword.fetch!(:single_valid_months)

    execute("""
    UPDATE allowances
    SET valid_until = valid_from + make_interval(months => #{months})
    WHERE valid_until IS NULL
    """)

    alter table(:allowances) do
      modify :valid_until, :utc_datetime, null: false
    end
  end

  def down do
    alter table(:allowances) do
      modify :valid_until, :utc_datetime, null: true
    end
  end
end
