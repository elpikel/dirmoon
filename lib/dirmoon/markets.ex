defmodule Dirmoon.Markets do
  @moduledoc """
  Markets: the countries and languages a Research Run can target, as the
  keyword API lists them (`DataForSEO.countries/0`, `DataForSEO.languages/0`,
  both free). Each list is cached in the database (`market_countries`,
  `market_languages`) and fetched again on first need once it is older than
  `config :dirmoon, :market_lists_max_age_days`. A fetch that fails or
  answers an empty list leaves the stored rows in use; with nothing stored it
  is an error the new research screen shows.

  A run may also target no country: the whole world. Its Volumes are asked
  for without a location and kept in the shared Metrics under one reserved
  location code (`world_location_code/0`); Google has no worldwide first
  page, so its first pages are read as seen from the country configured as
  `first_page_country_for_world` in `config :dirmoon, Dirmoon.Markets`.
  """

  import Ecto.Query

  alias Dirmoon.DataForSEO
  alias Dirmoon.Markets.Country
  alias Dirmoon.Markets.Language
  alias Dirmoon.Repo

  require Logger

  @default_market %{country_code: "US", language_code: "en"}
  @world_location_code 0

  @doc """
  The countries a run can target, sorted by name: `{:ok, [%Country{}]}`, or
  `{:error, reason}` when none are stored and the keyword API gives none.
  """
  def countries, do: stored_or_fetched(Country)

  @doc """
  The languages a run's Phrases can be in, sorted by name:
  `{:ok, [%Language{}]}`, or `{:error, reason}` when none are stored and the
  keyword API gives none.
  """
  def languages, do: stored_or_fetched(Language)

  @doc """
  The cities of the country with `country_code` that the typed `city` can
  mean, as the keyword API lists them (`DataForSEO.cities_named/1`, free and
  asked every time): "Portland" is every Portland of the country,
  "Portland, Oregon" the one in Oregon. Each has its `location_code` and
  the `name` a run keeps for it: the city's own name when it is the only
  one, otherwise the name with what tells it from the others, without the
  country ("Portland, Oregon"). Sorted by name.

  Returns `{:ok, [%{location_code: integer, name: String.t()}]}` (empty for
  none) or the keyword API's `{:error, reason}`.
  """
  def cities_named(%{city: city, country_code: country_code}) when is_binary(city) and is_binary(country_code) do
    with {:ok, cities} <- DataForSEO.cities_named(%{city: city, country_code: country_code}) do
      {:ok, cities |> named_apart() |> Enum.sort_by(& &1.name)}
    end
  end

  defp named_apart([%{name: name} = only_city]), do: [%{only_city | name: name |> String.split(",") |> hd()}]
  defp named_apart(cities), do: Enum.map(cities, &%{&1 | name: without_country(&1.name)})

  defp without_country(name) do
    case String.split(name, ",") do
      [city_only] -> city_only
      parts -> parts |> Enum.drop(-1) |> Enum.join(", ")
    end
  end

  @doc """
  The stored country and language with the given codes, each nil when the
  code is missing or not in the stored lists, and, for no country (the
  whole world), the stored country its first pages are read from
  (`first_page_country_code/0`; nil when it isn't stored). Never asks the
  keyword API.
  """
  def find_market(%{country_code: nil, language_code: language_code}) do
    %{
      country: nil,
      language: find_stored(Language, language_code: language_code),
      first_page_country: find_stored(Country, country_code: first_page_country_code())
    }
  end

  def find_market(%{country_code: country_code, language_code: language_code}) do
    %{
      country: find_stored(Country, country_code: country_code),
      language: find_stored(Language, language_code: language_code),
      first_page_country: nil
    }
  end

  @doc """
  The ISO code of the country whose Google first page a whole-world run
  reads (`config :dirmoon, Dirmoon.Markets`, `first_page_country_for_world`).
  """
  def first_page_country_code do
    :dirmoon
    |> Application.fetch_env!(__MODULE__)
    |> Keyword.fetch!(:first_page_country_for_world)
  end

  @doc """
  The location code the shared Metrics of a whole-world run are kept under.
  No keyword API location has it: a worldwide request is sent without a
  location (`with_location/2`).
  """
  def world_location_code, do: @world_location_code

  @doc """
  A keyword API request for `location_code`: with that `location_code`, or
  without any for `world_location_code/0`, which asks for worldwide figures.
  """
  def with_location(request, @world_location_code) when is_map(request), do: request

  def with_location(request, location_code) when is_map(request) and is_integer(location_code),
    do: Map.put(request, :location_code, location_code)

  @doc """
  The market a first run starts from: the United States, in English.
  """
  def default_market, do: @default_market

  defp find_stored(_schema, [{_field, nil}]), do: nil
  defp find_stored(schema, clauses), do: Repo.get_by(schema, clauses)

  defp stored_or_fetched(schema) do
    stored = list_stored(schema)

    if fresh?(stored), do: {:ok, stored}, else: refresh(schema, stored)
  end

  defp list_stored(schema) do
    schema
    |> from(as: :entry)
    |> order_by([entry: entry], asc: entry.name)
    |> Repo.all()
  end

  defp fresh?([]), do: false

  defp fresh?(stored) do
    fresh_since = DateTime.shift(DateTime.utc_now(:second), day: -max_age_days())
    Enum.all?(stored, &DateTime.after?(&1.fetched_at, fresh_since))
  end

  defp refresh(schema, stored) do
    case fetch(schema) do
      {:ok, [_entry | _more] = entries} -> {:ok, store(schema, entries)}
      {:ok, []} -> schema |> not_refreshed(:empty_list) |> then(&fall_back(stored, &1))
      {:error, reason} -> schema |> not_refreshed(reason) |> then(&fall_back(stored, &1))
    end
  end

  # Says in the server log why a list could not be fetched: the screen only
  # says it couldn't be loaded. A reason that isn't plain text or a name is
  # not written out, since it may carry a whole answer.
  defp not_refreshed(schema, reason) do
    Logger.warning("Markets: could not fetch #{list_name(schema)} from the keyword API: #{reason_text(reason)}")
    reason
  end

  defp list_name(Country), do: "the countries"
  defp list_name(Language), do: "the languages"

  defp reason_text(reason) when is_binary(reason), do: reason
  defp reason_text(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_text(_other), do: "a failure without a plain reason"

  defp fall_back([], reason), do: {:error, reason}
  defp fall_back(stored, _reason), do: {:ok, stored}

  defp fetch(Country), do: DataForSEO.countries()
  defp fetch(Language), do: DataForSEO.languages()

  defp unique_key(Country), do: :country_code
  defp unique_key(Language), do: :language_code

  defp store(schema, entries) do
    fetched_at = DateTime.utc_now(:second)
    key = unique_key(schema)

    rows =
      entries
      |> Enum.uniq_by(&Map.fetch!(&1, key))
      |> Enum.map(&Map.put(&1, :fetched_at, fetched_at))

    {:ok, stored} =
      Repo.transact(fn ->
        Repo.insert_all(schema, rows, on_conflict: {:replace_all_except, [key]}, conflict_target: [key])

        schema
        |> from(as: :entry)
        |> where([entry: entry], entry.fetched_at < ^fetched_at)
        |> Repo.delete_all()

        {:ok, list_stored(schema)}
      end)

    stored
  end

  defp max_age_days, do: Application.fetch_env!(:dirmoon, :market_lists_max_age_days)
end
