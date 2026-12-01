defmodule Dirmoon.Phrases.Volumes do
  @moduledoc """
  Step 3: Volume, CPC and Trend for the run's kept Phrases in the country (or
  worldwide, asked for without a location, for a whole-world run) and,
  when the run has a city that resolves to a keyword API location, in the
  city. Only Phrases without fresh Metrics for a location are requested
  (fresh Metrics are shared across runs, ADR-0002), in batches of at most
  `Dirmoon.DataForSEO.max_phrases/0`, each through the run's ledger. The city
  is looked up once and its location code kept on the run; a city that
  doesn't resolve is recorded too, so it is never looked up again.

  A kept Phrase Google Ads can't count (`Dirmoon.Phrases.Countable`) is
  never sent: it becomes a Rejected Phrase with the plain reason. When the
  keyword API still refuses a batch and names the refused Phrase, that
  Phrase is rejected (`Countable.refused_reason/0`) and the batch is sent
  again without it, at most five times per batch; after
  that, or when the named text matches no Phrase of the batch, the batch is
  split in halves until the refused Phrases are alone, and a batch of one
  that is refused is rejected. Each refusal is logged with the service's
  code and message. A batch without the Phrase is a new request for the
  ledger, so nothing already paid is asked again.

  The Step reports its progress after each batch (`Research.report_progress/3`):
  of the run's kept Phrases (`total`), how many have Metrics for the place
  it is on (`done`: fresh ones count from the start, so a retry carries on
  where the last attempt stopped), and the place (`"country"`, `"world"` or
  `"city"`).
  """

  alias Dirmoon.DataForSEO
  alias Dirmoon.Format
  alias Dirmoon.Markets
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Countable
  alias Dirmoon.Phrases.LedgerRows
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.Research
  alias Dirmoon.Research.Ledger
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.Steps

  require Logger

  @step_number Steps.number!(:volumes)
  @named_refusal_limit 5
  @country_place "country"
  @world_place "world"
  @city_place "city"
  @left_out_forms %{one: "search left out", other: "searches left out"}
  @trend_suffix "the last 12 months"
  @worldwide_result "Worldwide, #{@trend_suffix}"
  @city_not_found_result "No numbers for the city, so I used the country's"

  @doc """
  Fetches the missing Metrics of the run's kept Phrases for the country and
  the city.

  Returns `{:ok, %{result: "Poland and Gdańsk, the last 12 months", output: output}}`
  (`"Worldwide, the last 12 months"` for a whole-world run)
  with `output` `%{"country" => coverage (the country's, or the whole world's), "city" => coverage | nil, "city_location_code" => integer | nil}`,
  a coverage being `%{"location_code", "requested", "reused"}`, or the keyword
  API's `{:error, reason}` (batches fetched before it stay in the ledger and
  their Metrics stay stored).
  """
  def fetch(%Run{} = run) do
    with {:ok, city_location} <- city_location(run),
         {:ok, country_coverage} <- cover(run, market_place(run)),
         {:ok, city_coverage} <- cover_city(run, city_location) do
      left_out = left_out(run)

      {:ok,
       %{
         result: result_line(run, %{city_location: city_location, left_out: length(left_out)}),
         output: %{
           "country" => country_coverage,
           "city" => city_coverage,
           "city_location_code" => if(is_integer(city_location), do: city_location),
           "left_out" => left_out
         }
       }}
    end
  end

  @doc """
  The Phrases Step 3 left out because Google couldn't count them, as its
  stored output lists them (`fetch/1`): `[%{"phrase_id" => run_phrase_id, "reason" => reason}]`.
  Step 4 keeps them left out when it decides every Phrase again.
  """
  def left_out_in_output(%{"left_out" => left_out}) when is_list(left_out), do: left_out
  def left_out_in_output(_output_without_left_out), do: []

  defp city_location(%Run{city: city}) when city in [nil, ""], do: {:ok, nil}
  defp city_location(%Run{city_location_code: code}) when is_integer(code), do: {:ok, code}

  defp city_location(run) do
    request = %{city: run.city, country_code: run.country_code}

    with {:ok, %{"location_code" => location_code}} <-
           Ledger.fetch(run, %{service: "dataforseo", operation: "find_location", request: request}, fn ->
             find_location(request)
           end) do
      store_city_location(run, location_code)
    end
  end

  defp find_location(request) do
    case DataForSEO.find_location(request) do
      {:ok, %{location_code: location_code, name: name, cost: cost}} ->
        {:ok, %{"location_code" => location_code, "name" => name}, cost}

      {:error, :not_found} ->
        {:ok, %{"location_code" => nil, "name" => nil}, Decimal.new(0)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp store_city_location(_run, nil), do: {:ok, :not_found}

  defp store_city_location(run, location_code) do
    with {:ok, _run} <- Research.put_city_location(run, location_code), do: {:ok, location_code}
  end

  defp cover_city(run, city_location) when is_integer(city_location),
    do: cover(run, %{location_code: city_location, name: @city_place})

  defp cover_city(_run, _no_city_location), do: {:ok, nil}

  defp cover(run, %{location_code: location_code} = place) do
    phrases = Phrases.phrases_needing_metrics(run, location_code)
    countable = leave_out_uncountable(run, phrases)
    batches = Enum.chunk_every(countable, DataForSEO.max_phrases())
    kept = Phrases.count_kept_for_run(run)

    with :ok <- fetch_batches(run, %{place: place, batches: batches, counted: kept - length(countable), total: kept}) do
      requested = length(phrases)

      {:ok,
       %{
         "location_code" => location_code,
         "requested" => requested,
         "reused" => Phrases.count_kept_for_run(run) - requested
       }}
    end
  end

  defp leave_out_uncountable(run, phrases) do
    {countable, uncountable} =
      phrases
      |> Enum.map(&%{phrase: &1, check: Countable.check(&1.phrase)})
      |> Enum.split_with(&(&1.check == :ok))

    uncountable
    |> Enum.group_by(fn %{check: {:error, reason}} -> reason end, & &1.phrase.id)
    |> Enum.each(fn {reason, keyword_ids} -> Phrases.reject_kept(run, %{keyword_ids: keyword_ids, reason: reason}) end)

    Enum.map(countable, & &1.phrase)
  end

  defp fetch_batches(run, %{place: place, batches: batches, counted: counted, total: total}) do
    report_progress(run, %{place: place, done: counted, total: total})

    batches
    |> Enum.reduce_while({:ok, counted}, fn batch, {:ok, done} ->
      case fetch_batch(run, %{
             location_code: place.location_code,
             phrases: batch,
             named_refusals_left: @named_refusal_limit
           }) do
        :ok ->
          done = done + length(batch)
          report_progress(run, %{place: place, done: done, total: total})
          {:cont, {:ok, done}}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, _done} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch_batch(run, %{location_code: location_code, phrases: phrases} = batch) do
    request =
      Markets.with_location(%{phrases: Enum.map(phrases, & &1.phrase), language_code: run.language_code}, location_code)

    case LedgerRows.fetch(run, %{operation: "search_volumes", request: request}, &DataForSEO.search_volumes/1) do
      {:ok, fetched} ->
        {:ok, _count} = Phrases.store_metrics(location_code, Map.put(fetched, :phrases, phrases))
        :ok

      {:error, {:refused_phrase, refusal}} ->
        warn_refusal(run, %{location_code: location_code, refusal: refusal, batch_size: length(phrases)})
        leave_out_refused(run, Map.put(batch, :refusal, refusal))

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp leave_out_refused(run, %{phrases: [phrase]}) do
    Phrases.reject_kept(run, %{keyword_ids: [phrase.id], reason: Countable.refused_reason()})
    :ok
  end

  defp leave_out_refused(run, %{phrases: phrases, refusal: refusal, named_refusals_left: named_refusals_left} = batch) do
    case named_phrase(phrases, refusal.phrase) do
      %Phrase{} = named when named_refusals_left > 0 ->
        Phrases.reject_kept(run, %{keyword_ids: [named.id], reason: Countable.refused_reason()})

        fetch_batch(run, %{
          batch
          | phrases: List.delete(phrases, named),
            named_refusals_left: named_refusals_left - 1
        })

      _unknown_or_limit_reached ->
        fetch_halves(run, batch)
    end
  end

  defp fetch_halves(run, %{phrases: phrases} = batch) do
    {first_half, second_half} = Enum.split(phrases, div(length(phrases), 2))

    with :ok <- fetch_batch(run, %{batch | phrases: first_half, named_refusals_left: 0}) do
      fetch_batch(run, %{batch | phrases: second_half, named_refusals_left: 0})
    end
  end

  defp named_phrase(phrases, refused_text) do
    wanted = Phrase.normalise(refused_text)
    Enum.find(phrases, &(Phrase.normalise(&1.phrase) == wanted))
  end

  defp warn_refusal(run, %{location_code: location_code, refusal: refusal, batch_size: batch_size}) do
    Logger.warning(
      "Step 3 for run #{run.id}, location #{inspect(location_code)}: the keyword API refused a batch of #{batch_size} " <>
        "phrases (status #{refusal.status_code}, #{refusal.message}); the refused phrase is left out"
    )
  end

  defp report_progress(run, %{place: place, done: done, total: total}) do
    Research.report_progress(run, @step_number, %{done: done, total: total, place: place.name})
  end

  defp left_out(run) do
    run
    |> Phrases.list_for_run(%{status: :rejected})
    |> Enum.map(&%{"phrase_id" => &1.id, "reason" => &1.rejection_reason})
  end

  defp market_place(run) do
    %{
      location_code: Run.market_location_code(run),
      name: if(Run.whole_world?(run), do: @world_place, else: @country_place)
    }
  end

  defp result_line(run, %{city_location: city_location, left_out: 0}), do: places_line(run, city_location)

  defp result_line(run, %{city_location: city_location, left_out: left_out}) do
    "#{places_line(run, city_location)}, #{left_out} #{Format.plural(left_out, @left_out_forms)}: " <>
      "Google can't count #{Format.plural(left_out, %{one: "it", other: "them"})}"
  end

  defp places_line(_run, :not_found), do: @city_not_found_result

  defp places_line(run, nil) do
    if Run.whole_world?(run), do: @worldwide_result, else: "#{run.country_name}, #{@trend_suffix}"
  end

  defp places_line(run, _city_location), do: "#{run.country_name} and #{run.city}, #{@trend_suffix}"
end
