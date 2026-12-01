defmodule Dirmoon.Repo.Migrations.AllowWholeWorldResearchRuns do
  use Ecto.Migration

  def up do
    alter table(:research_runs) do
      modify :country_code, :string, null: true, from: {:string, null: false}
      modify :country_name, :string, null: true, from: {:string, null: false}
      modify :location_code, :integer, null: true, from: {:integer, null: false}
      add :first_page_country_code, :string
      add :first_page_country_name, :string
      add :first_page_location_code, :integer
    end

    create constraint(:research_runs, :research_runs_country_all_or_none,
             check: """
             (country_code IS NULL AND country_name IS NULL AND location_code IS NULL)
             OR (country_code IS NOT NULL AND country_name IS NOT NULL AND location_code IS NOT NULL)
             """
           )

    create constraint(:research_runs, :research_runs_city_needs_country,
             check: "country_code IS NOT NULL OR (city IS NULL AND city_location_code IS NULL)"
           )

    create constraint(:research_runs, :research_runs_first_page_country_only_for_whole_world,
             check: """
             (country_code IS NULL AND first_page_country_code IS NOT NULL
               AND first_page_country_name IS NOT NULL AND first_page_location_code IS NOT NULL)
             OR (country_code IS NOT NULL AND first_page_country_code IS NULL
               AND first_page_country_name IS NULL AND first_page_location_code IS NULL)
             """
           )

    create constraint(:research_runs, :research_runs_country_required_for_existing_site,
             check: "mode <> 'existing_site' OR country_code IS NOT NULL"
           )
  end

  # Rolling back is refused by Postgres while any whole-world run exists: putting
  # NOT NULL back on country_code fails with "contains null values" and the
  # transaction keeps everything as it was. Delete or reassign those runs first.
  def down do
    alter table(:research_runs) do
      modify :country_code, :string, null: false, from: {:string, null: true}
      modify :country_name, :string, null: false, from: {:string, null: true}
      modify :location_code, :integer, null: false, from: {:integer, null: true}
    end

    drop constraint(:research_runs, :research_runs_country_required_for_existing_site)
    drop constraint(:research_runs, :research_runs_first_page_country_only_for_whole_world)
    drop constraint(:research_runs, :research_runs_city_needs_country)
    drop constraint(:research_runs, :research_runs_country_all_or_none)

    alter table(:research_runs) do
      remove :first_page_country_code
      remove :first_page_country_name
      remove :first_page_location_code
    end
  end
end
