defmodule Dirmoon.Competition.Check do
  @moduledoc """
  Step 5: who holds Google's top 10 for the run's best Phrases. The
  `serp_phrase_limit` kept Phrases in a Niche with the highest Market
  Volume are checked one by one, in that order (Google's first page is read
  in the run's city, else its country, else, for a whole-world run, its
  stored first-page country: `Run.first_page_location_code/1`):

    * the top 10 comes from a fresh shared SERP Snapshot when there is one,
      otherwise it is bought through the run's ledger and stored as a new
      snapshot;
    * the LLM labels each result with a Page Type for this business, through
      the run's ledger; the answer is checked inside the ledger call, so only
      an answer labelling every result is recorded; a result from a big
      site (`Competition.big_site?/1`) is recorded as a portal whatever the
      model called it;
    * the labels and the verdict are stored for the run, subscribers get
      the checked Phrase (`Research.broadcast_progress/2`) and the Step
      reports how many of the picked Phrases it has been through
      (`Research.report_progress/3`, Phrases assessed by an earlier attempt
      counting at once).

  A Phrase the run already assessed is not checked again, so a retry
  continues where the last attempt stopped, and a top 10 the run already
  bought is replayed from its ledger rather than taken from the shared
  snapshots. The step stops between Phrases once the run is no longer
  running.

  When DataForSEO can't fetch one Phrase's first page
  (`{:service_error, …}` from `DataForSEO.serp_top10/1`), nothing else is
  asked for it: a warning is logged and, once the step finishes, the Phrase
  becomes a Rejected Phrase ("Google's first page couldn't be read for this
  search"), out of its Niche. When no Phrase is checked at all, the step
  fails with the service's message and rejects nothing.
  """

  alias Dirmoon.Competition
  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.DataForSEO
  alias Dirmoon.LLM
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.Research
  alias Dirmoon.Research.Ledger
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.Steps
  alias Dirmoon.WebPage.HostName

  require Logger

  @step_number Steps.number!(:competition)
  @no_phrases_result "No searches to check"
  @unreadable_first_page_reason "I couldn't read the first 10 results Google shows for this search"
  @unlabelled_results_error "The model did not label every result"
  @page_type_names Enum.map(SerpAssessment.page_types(), &Atom.to_string/1)
  @portal "portal"

  @system """
  You are an SEO specialist. You get Google's first page of results for one phrase. \
  You give each result exactly one page type, from the point of view of the business described. \
  You answer only in JSON that matches the schema.\
  """

  @schema %{
    type: "object",
    properties: %{
      labels: %{
        type: "array",
        items: %{
          type: "object",
          properties: %{
            position: %{type: "integer"},
            page_type: %{type: "string", enum: @page_type_names}
          },
          required: ["position", "page_type"]
        }
      }
    },
    required: ["labels"]
  }

  @doc "The reason of a Phrase whose first 10 results couldn't be read, as stored."
  def unreadable_first_page_reason, do: @unreadable_first_page_reason

  @doc """
  Checks the competition for the run's best Phrases.

  Returns `{:ok, %{result: "30 of 30 searches checked", output: output}}` with
  `output` `%{"checked", "total", "reused_snapshots", "weak", "medium", "strong",
  "rejected", "rejected_phrases"}` (`total` counts the picked Phrases still
  kept; each rejected one is `%{"phrase_id", "location_code", "status_code",
  "message"}`),
  `{:skip, "No searches to check"}` when no kept Phrase is in a Niche,
  `:stopped` when the run stopped meanwhile,
  `{:error, "The model did not label every result"}`, or the keyword API's
  or LLM's `{:error, reason}`. Phrases assessed before an error stay
  assessed.
  """
  def check(%Run{} = run) do
    case Phrases.top_kept_in_niches(run, phrase_limit()) do
      [] -> {:skip, @no_phrases_result}
      phrases -> check_phrases(run, phrases)
    end
  end

  defp check_phrases(run, phrases) do
    total = length(phrases)
    assessments = Competition.assessments_for_run(run)

    Research.report_progress(run, @step_number, %{
      done: Enum.count(phrases, &Map.has_key?(assessments, &1.id)),
      total: total
    })

    phrases
    |> Enum.reduce_while(%{assessed: [], rejected: []}, fn phrase, progress ->
      case assess(run, %{phrase: phrase, assessment: Map.get(assessments, phrase.id)}) do
        {:ok, assessment} ->
          assessed = [assessment | progress.assessed]
          broadcast_progress(run, %{phrase: phrase, assessment: assessment, checked: length(assessed), total: total})
          report_progress(run, %{progress | assessed: assessed}, total)
          {:cont, %{progress | assessed: assessed}}

        {:error, {:service_error, failure}} ->
          warn_service_error(run, %{phrase: phrase, failure: failure})
          rejected = [rejected(run, %{phrase: phrase, failure: failure}) | progress.rejected]
          report_progress(run, %{progress | rejected: rejected}, total)
          {:cont, %{progress | rejected: rejected}}

        stopped_or_error ->
          {:halt, stopped_or_error}
      end
    end)
    |> outcome(%{run: run, total: total})
  end

  defp outcome(%{assessed: [], rejected: [%{"message" => message} | _earlier]}, _context), do: {:error, message}

  defp outcome(%{assessed: assessed, rejected: rejected}, %{run: run, total: total}) do
    rejected = Enum.reverse(rejected)
    kept = total - length(rejected)

    Phrases.reject_kept(run, %{keyword_ids: Enum.map(rejected, & &1["phrase_id"]), reason: @unreadable_first_page_reason})

    {:ok,
     %{
       result: Competition.checked_line(length(assessed), kept, length(rejected)),
       output: output(%{assessed: assessed, rejected: rejected, total: kept})
     }}
  end

  defp outcome(stopped_or_error, _context), do: stopped_or_error

  defp rejected(run, %{phrase: phrase, failure: %{status_code: status_code, message: message}}) do
    %{
      "phrase_id" => phrase.id,
      "location_code" => Run.first_page_location_code(run),
      "status_code" => status_code,
      "message" => message
    }
  end

  defp assess(_run, %{assessment: %SerpAssessment{} = assessment}), do: {:ok, assessment}

  defp assess(run, %{phrase: phrase}) do
    with :ok <- ensure_running(run),
         {:ok, %{snapshot: snapshot, reused?: reused?}} <- snapshot(run, phrase),
         {:ok, labels} <- labels(run, %{phrase: phrase, results: snapshot.results}) do
      Competition.store_assessment(run, %{
        keyword_id: phrase.id,
        serp_snapshot_id: snapshot.id,
        labels: labels,
        verdict: Competition.verdict(labels),
        reused_snapshot: reused?
      })
    end
  end

  defp ensure_running(run) do
    if Research.running?(run), do: :ok, else: :stopped
  end

  defp warn_service_error(run, %{phrase: phrase, failure: failure}) do
    Logger.warning(
      "Step 5 couldn't read Google's first page for run #{run.id}, phrase #{phrase.id}, " <>
        "location #{Run.first_page_location_code(run)}: status #{failure.status_code}, #{failure.message}; " <>
        "the search is left out"
    )
  end

  defp snapshot(run, %Phrase{} = phrase) do
    top10_request = top10_request(run, phrase)

    if Ledger.recorded?(run, top10_request) do
      buy_snapshot(run, %{phrase: phrase, top10_request: top10_request})
    else
      case Competition.fresh_snapshot(phrase.id, Run.first_page_location_code(run)) do
        nil -> buy_snapshot(run, %{phrase: phrase, top10_request: top10_request})
        snapshot -> {:ok, %{snapshot: snapshot, reused?: true}}
      end
    end
  end

  defp top10_request(run, phrase) do
    %{
      service: "dataforseo",
      operation: "serp_top10",
      request: %{
        phrase: phrase.phrase,
        location_code: Run.first_page_location_code(run),
        language_code: run.language_code
      }
    }
  end

  defp buy_snapshot(run, %{phrase: phrase, top10_request: top10_request}) do
    with {:ok, %{"rows" => results, "raw" => raw, "fetched_at" => fetched_at}} <-
           Ledger.fetch(run, top10_request, fn -> fetch_top10(top10_request.request) end) do
      {:ok, fetched_at, 0} = DateTime.from_iso8601(fetched_at)

      snapshot =
        Competition.store_snapshot(%{
          keyword_id: phrase.id,
          location_code: Run.first_page_location_code(run),
          language_code: run.language_code,
          fetched_at: fetched_at,
          results: results,
          raw: raw
        })

      {:ok, %{snapshot: snapshot, reused?: false}}
    end
  end

  defp fetch_top10(request) do
    with {:ok, %{rows: rows, raw: raw, cost: cost}} <- DataForSEO.serp_top10(request) do
      fetched_at = :second |> DateTime.utc_now() |> DateTime.to_iso8601()

      results =
        rows
        |> Enum.sort_by(& &1.position)
        |> Enum.map(&%{"position" => &1.position, "url" => &1.url, "domain" => &1.domain, "title" => &1.title})

      {:ok, %{"rows" => results, "raw" => raw, "fetched_at" => fetched_at}, cost}
    end
  end

  defp labels(_run, %{results: []}), do: {:ok, []}

  defp labels(run, %{phrase: phrase, results: results}) do
    request = label_request(run, %{phrase: phrase.phrase, results: results})

    with {:ok, %{"labels" => labels}} <-
           Ledger.fetch(run, %{service: "llm", operation: "label_serp", request: request}, fn ->
             cleaned_labels(request, results)
           end) do
      {:ok, labels}
    end
  end

  defp cleaned_labels(request, results) do
    with {:ok, answer, cost} <- LLM.structured(request),
         {:ok, labels} <- clean_labels(answer, results),
         do: {:ok, %{"labels" => labels}, cost}
  end

  defp clean_labels(answer, results) do
    positions = MapSet.new(results, & &1["position"])

    labels =
      answer
      |> Map.get("labels")
      |> List.wrap()
      |> Enum.filter(&(is_map(&1) and MapSet.member?(positions, &1["position"]) and &1["page_type"] in @page_type_names))
      |> Enum.uniq_by(& &1["position"])
      |> Enum.sort_by(& &1["position"])
      |> Enum.map(&%{"position" => &1["position"], "page_type" => page_type(&1, results)})

    if length(labels) == MapSet.size(positions), do: {:ok, labels}, else: {:error, @unlabelled_results_error}
  end

  # A result from a big site is a big portal whatever the model called it:
  # a business's page rarely gets ahead of Yelp or Reddit, so they must not
  # count as a directory or forum that is easy to beat.
  defp page_type(%{"position" => position, "page_type" => page_type}, results) do
    result = Enum.find(results, &(&1["position"] == position))
    if Competition.big_site?(result["domain"]), do: @portal, else: page_type
  end

  defp label_request(run, %{phrase: phrase, results: results}) do
    typed_results =
      Enum.map(results, &%{position: &1["position"], url: &1["url"], domain: &1["domain"], title: &1["title"]})

    %{
      task: :label_serp,
      system: @system,
      prompt: prompt(run, %{phrase: phrase, results: typed_results}),
      schema: @schema,
      input: %{phrase: phrase, results: typed_results}
    }
  end

  defp prompt(run, %{phrase: phrase, results: results}) do
    Enum.join(
      [
        "Business description:\n#{run.description}",
        mode_line(run),
        "Phrase (in #{run.language_name}): #{phrase}",
        "Give each result one page type: " <>
          "direct_competitor (a business offering the same as the business described), " <>
          "directory (a small or local business directory or comparison site), " <>
          "forum (a small forum or question-and-answer site), " <>
          "portal (a big, well-known site a small business can't get ahead of: a national directory or review " <>
          "site such as Yelp or Tripadvisor, a marketplace such as Amazon, a social network, a big forum such " <>
          "as Reddit or Quora, classifieds or a news site), " <>
          "blog (an article or guide). Label every result, pointing to it by its position.",
        "Results (position. domain: title (address)):\n" <> Enum.map_join(results, "\n", &serp_result_line/1)
      ],
      "\n\n"
    )
  end

  defp mode_line(%Run{mode: :existing_site, domain: domain}),
    do: "Mode: existing site, domain: #{HostName.to_unicode(domain)}."

  defp mode_line(%Run{mode: :new_idea}), do: "Mode: new idea, the business has no site yet."

  defp serp_result_line(%{position: position, url: url, domain: domain, title: title}) do
    "#{position}. #{domain}: #{title || "no title"} (#{url})"
  end

  defp report_progress(run, %{assessed: assessed, rejected: rejected}, total) do
    Research.report_progress(run, @step_number, %{done: length(assessed) + length(rejected), total: total})
  end

  defp broadcast_progress(run, %{phrase: phrase, assessment: assessment, checked: checked, total: total}) do
    Research.broadcast_progress(run, %{
      step: @step_number,
      checked: checked,
      total: total,
      phrase: phrase.phrase,
      keyword_id: phrase.id,
      holders: Competition.holders(assessment.labels),
      verdict: assessment.verdict
    })
  end

  defp output(%{assessed: assessments, rejected: rejected, total: total}) do
    verdict_counts = Enum.frequencies_by(assessments, & &1.verdict)

    %{
      "checked" => length(assessments),
      "total" => total,
      "reused_snapshots" => Enum.count(assessments, & &1.reused_snapshot),
      "weak" => Map.get(verdict_counts, :weak, 0),
      "medium" => Map.get(verdict_counts, :medium, 0),
      "strong" => Map.get(verdict_counts, :strong, 0),
      "rejected" => length(rejected),
      "rejected_phrases" => rejected
    }
  end

  defp phrase_limit, do: Application.fetch_env!(:dirmoon, :serp_phrase_limit)
end
