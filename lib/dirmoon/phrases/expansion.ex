defmodule Dirmoon.Phrases.Expansion do
  @moduledoc """
  Step 2: turns the run's Seeds (Step 1's output) into the Phrases people
  really type, through the keyword API, in batches of at most
  `Dirmoon.DataForSEO.max_seeds/0` Seeds. Every batch goes through the run's
  ledger (`Dirmoon.Phrases.LedgerRows`), so a retry or a resume never buys a
  batch twice. A Seed Google Ads can't take (`Dirmoon.Phrases.Countable`)
  is left out before any batch is sent; it is not a Phrase, so nothing is
  rejected, and the output counts it. When the keyword API still refuses a
  batch and names a Seed in it, that Seed is left out and the rest of the
  batch is sent again (logged with the service's code and message); a
  refusal naming no Seed of the batch fails the Step. The Step reports how many Seeds it
  has looked up after each batch (`Research.report_progress/3`); a retry
  replays the batches already bought, so its count only climbs.
  """

  alias Dirmoon.DataForSEO
  alias Dirmoon.Format
  alias Dirmoon.Markets
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Countable
  alias Dirmoon.Phrases.LedgerRows
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.PlainFailure
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.Steps

  require Logger

  @step_number Steps.number!(:expansion)
  @seeds_step_number Steps.number!(:seeds)
  @no_seeds_error PlainFailure.step_reason(:no_seeds)
  @no_phrases_error PlainFailure.step_reason(:no_real_phrases)
  @phrase_forms %{one: "real search", other: "real searches"}

  @doc """
  Expands the run's Seeds and stores the Phrases with their Market Volumes:
  the country's, or worldwide ones (asked for without a location) for a
  whole-world run.

  Returns `{:ok, %{result: "412 real searches", output: %{"phrases" => 412, "requests" => 2, "seeds_left_out" => 0}}}`,
  `{:error, PlainFailure.step_reason(:no_seeds)}` (no Seed in Step 1's output that Google can count),
  `{:error, PlainFailure.step_reason(:no_real_phrases)}`
  or the keyword API's `{:error, reason}` (batches fetched before it stay in
  the ledger).
  """
  def expand(%Run{} = run) do
    with {:ok, all_seeds} <- seeds(run),
         {:ok, seeds} <- countable_seeds(all_seeds),
         batches = Enum.chunk_every(seeds, DataForSEO.max_seeds()),
         {:ok, rows} <- fetch_rows(run, %{batches: batches, total: length(seeds)}),
         {:ok, count} when count > 0 <- Phrases.store_expansion(run, rows) do
      {:ok,
       %{
         result: result_line(count),
         output: %{
           "phrases" => count,
           "requests" => length(batches),
           "seeds_left_out" => length(all_seeds) - length(seeds)
         }
       }}
    else
      {:ok, 0} -> {:error, @no_phrases_error}
      {:error, reason} -> {:error, reason}
    end
  end

  defp seeds(run) do
    case Research.step_output(run, @seeds_step_number) do
      {:ok, %{"seeds" => [_seed | _more] = seeds}} -> {:ok, seeds}
      _missing_or_empty -> {:error, @no_seeds_error}
    end
  end

  defp countable_seeds(seeds) do
    case Enum.filter(seeds, &Countable.countable?/1) do
      [] -> {:error, @no_seeds_error}
      countable -> {:ok, countable}
    end
  end

  defp fetch_rows(run, %{batches: batches, total: total}) do
    Research.report_progress(run, @step_number, %{done: 0, total: total})

    batches
    |> Enum.reduce_while(%{rows: [], done: 0}, fn batch, fetched ->
      case fetch_batch(run, batch) do
        {:ok, batch_rows} ->
          done = fetched.done + length(batch)
          Research.report_progress(run, @step_number, %{done: done, total: total})
          {:cont, %{rows: [batch_rows | fetched.rows], done: done}}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
    |> case do
      %{rows: reversed_batch_rows} -> {:ok, reversed_batch_rows |> Enum.reverse() |> Enum.concat()}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch_batch(_run, []), do: {:ok, []}

  defp fetch_batch(run, batch) do
    request = Markets.with_location(%{seeds: batch, language_code: run.language_code}, Run.market_location_code(run))

    case LedgerRows.fetch(run, %{operation: "phrase_ideas", request: request}, &DataForSEO.phrase_ideas/1) do
      {:ok, %{rows: rows}} -> {:ok, rows}
      {:error, {:refused_phrase, refusal}} -> leave_out_refused_seed(run, %{batch: batch, refusal: refusal})
      {:error, reason} -> {:error, reason}
    end
  end

  defp leave_out_refused_seed(run, %{batch: batch, refusal: refusal}) do
    Logger.warning(
      "Step 2 for run #{run.id}: the keyword API refused a batch of #{length(batch)} seeds (" <>
        "status #{refusal.status_code}, #{refusal.message})"
    )

    refused_text = Phrase.normalise(refusal.phrase)

    case Enum.reject(batch, &(Phrase.normalise(&1) == refused_text)) do
      ^batch -> {:error, refusal.message}
      rest -> fetch_batch(run, rest)
    end
  end

  defp result_line(count), do: "#{count} #{Format.plural(count, @phrase_forms)}"
end
