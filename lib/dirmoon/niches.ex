defmodule Dirmoon.Niches do
  @moduledoc """
  Niches: the groups of a Research Run's Phrases that share a search intent,
  stored in `clusters`. Per run, so per Account; callers pass a `%Run{}` they
  already resolved through the Scope, and functions that take a Niche id
  take the `Scope` and only see the Scope's Account's Niches (a foreign id is
  not found and changes nothing).
  """

  import Ecto.Query

  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Billing
  alias Dirmoon.Competition
  alias Dirmoon.Niches.Answer
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Niches.Recommendation
  alias Dirmoon.Pages
  alias Dirmoon.Pages.Page
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Demand
  alias Dirmoon.Repo
  alias Dirmoon.Research
  alias Dirmoon.Research.Pipeline
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.Steps

  @omitted_reason "left out by the model"
  @brief_step Steps.number!(:brief)

  @doc """
  Stores Step 4's answer for the run in one transaction, replacing whatever
  an earlier pass stored: the run's Niches are deleted and its Phrases kept
  again first, so storing twice never duplicates anything.

  `grouping` is `%{niches: [%{name:, intent:, reading:, phrase_ids:}], rejected: [%{phrase_id:, reason:}]}`
  with RunPhrase ids; Niches get their `position` from the list order.
  Rejected Phrases get their reason, and every Phrase of the run the grouping
  doesn't mention is rejected as "#{@omitted_reason}".

  Returns `{:ok, %{niches: count, kept: phrases_in_niches, rejected: rejected_phrases}}`.
  """
  def store_grouping(%Run{} = run, %{niches: niches, rejected: rejected}) when is_list(niches) and is_list(rejected) do
    Repo.transact(fn ->
      delete_for_run(run)
      Phrases.clear_grouping(run)

      kept =
        run
        |> insert_niches(niches)
        |> Enum.map(&Phrases.assign_to_niche(run, &1))
        |> Enum.sum()

      rejected_by_model =
        rejected
        |> Enum.group_by(& &1.reason, & &1.phrase_id)
        |> Enum.map(fn {reason, phrase_ids} -> Phrases.reject(run, %{phrase_ids: phrase_ids, reason: reason}) end)
        |> Enum.sum()

      omitted = Phrases.reject_ungrouped(run, @omitted_reason)

      {:ok, %{niches: length(niches), kept: kept, rejected: rejected_by_model + omitted}}
    end)
  end

  @doc "How many Niches the run has, whatever their status."
  def count_for_run(%Run{id: run_id}) do
    Niche
    |> from(as: :niche)
    |> where([niche: niche], niche.run_id == ^run_id)
    |> Repo.aggregate(:count)
  end

  @doc """
  The run's Niches in the order the model returned them (`position`), each
  with `phrase_count` set.
  """
  def list_for_run(%Run{id: run_id}) do
    Niche
    |> from(as: :niche)
    |> join(:left, [niche: niche], run_phrase in assoc(niche, :run_phrases), as: :run_phrase)
    |> where([niche: niche], niche.run_id == ^run_id)
    |> group_by([niche: niche], niche.id)
    |> order_by([niche: niche], asc: niche.position)
    |> select_merge([run_phrase: run_phrase], %{phrase_count: count(run_phrase.id)})
    |> Repo.all()
  end

  @doc """
  The run's Niches as the results screen lists them, in rank order
  (`Dirmoon.Niches.Recommendation.rank/1`: Go, then Harder, then Skip),
  rejected ones included (`Niche.choosable?/1` tells them apart); a Niche
  left with no kept Phrase (Step 5 rejects a Phrase whose first page
  couldn't be read) is left out, though its row stays. Each
  carries the market totals of its kept Phrases
  (`Dirmoon.Phrases.market_totals/1`): its `demand` in the `place` the run
  is judged on (one place for every Niche of the run) and the
  Volume-weighted `cpc`; what its assessed Phrases' first pages pooled
  say: the `competition` (verdict and
  who holds them), the `beatable_share` of blogs, forums and directories and
  the `first_page` counts (`Dirmoon.Competition.first_page_counts/1`), all
  nil when none of its Phrases was checked; and its `recommendation`, worked
  out with the skip cut-off of that place (`config :dirmoon, Dirmoon.Niches`).
  Nothing is stored. Three queries, whatever the number of Niches.

  Returns `[%{niche: %Niche{}, demand: integer, cpc: Decimal | nil, place: :city | :country | :world, competition: %{verdict: atom, holders: String.t()} | nil, beatable_share: float | nil, first_page: %{direct:, weak:, other:, total:} | nil, recommendation: :go | :harder | :skip}]`.
  """
  def list_summaries(%Run{} = run) do
    assessment_summaries = Competition.assessment_summaries_for_run(run)
    %{place: place, by_niche: totals_by_niche} = Phrases.market_totals(run)
    skip_below = skip_cut_off(place)

    run
    |> list_for_run()
    |> Enum.filter(&Map.has_key?(totals_by_niche, &1.id))
    |> Enum.map(fn niche ->
      totals = Map.fetch!(totals_by_niche, niche.id)
      first_page = pooled_first_page(totals.keyword_ids, assessment_summaries)

      %{
        niche: niche,
        demand: totals.demand,
        cpc: totals.cpc,
        place: place,
        competition: first_page.competition,
        beatable_share: first_page.beatable_share,
        first_page: first_page.counts,
        recommendation: Recommendation.for(%{demand: totals.demand, verdict: first_page.verdict}, skip_below)
      }
    end)
    |> Recommendation.rank()
  end

  @doc """
  The run's Answer (`Dirmoon.Niches.Answer.build/2`) from `summaries` (as
  `list_summaries/1` returns them), with the cut-offs of the place the run
  is judged on (`config :dirmoon, Dirmoon.Niches`), taken from the
  summaries (`Dirmoon.Phrases.judged_place/1` when there are none), and
  from the kept Phrases of the Niches on offer their number and the most
  typed one with its CPC and currency (`Dirmoon.Phrases.kept_overview/2`).

  Returns `%{band: :none | :some | :many | :no_niches, demand: integer, place: :city | :country | :world, skip_below: integer, many_from: integer, niches: integer, checked: integer, weak: integer, phrases: integer, top_phrase: %{phrase:, volume:, cpc:, currency:} | nil, map: %{checked: integer, with_map: integer}}`
  (`map`: for how many of the run's checked Phrases Google shows a map of
  local businesses, `Dirmoon.Competition.map_counts_for_run/1`).
  """
  def answer(%Run{} = run, summaries) when is_list(summaries) do
    place = judged_place(run, summaries)
    on_offer_ids = for %{niche: niche} <- summaries, Niche.choosable?(niche), do: niche.id

    %{kept: kept, most_typed: most_typed} = Phrases.kept_overview(run, %{place: place, niche_ids: on_offer_ids})

    run_facts =
      Map.merge(cut_offs(place), %{
        place: place,
        phrases: kept,
        top_phrase: most_typed,
        map: Competition.map_counts_for_run(run)
      })

    Answer.build(summaries, run_facts)
  end

  @doc """
  What the results screen shows of one of the run's Niches: its kept
  Phrases, highest Volume in the place the run is judged on first (those
  without one last), each with its Market (country or whole world) and city
  Volume, CPC, who holds its top 10 (nil when it wasn't checked) and the
  site's Current Position and whether that makes it a Quick Win; the best
  Current Position of its Phrases (nil when none ranks);
  how many of its Phrases are Quick Wins; Google's first page of each checked
  Phrase, result by result (`Dirmoon.Competition.first_page/1`); the
  Niche's page, if it has one; and its `trend`, the monthly searches in the
  place the run is judged on (`Dirmoon.Phrases.trend_for_niche/3`, empty
  when no Phrase has monthly figures). `place` is that place when the caller
  already knows it (a summary's `place`); otherwise it is asked
  (`Dirmoon.Phrases.judged_place/1`).

  Returns `%{phrases: [%{id:, phrase:, volume:, city_volume:, cpc:, currency:, holders:, current_position:, quick_win?:}], first_pages: [%{id:, phrase:, results: [map], map: [%{name:, rating:, reviews:}]}], best_position: Decimal | nil, quick_win_count: integer, page: %Page{} | nil, trend: [%{year:, month:, volume:}], checked_share: integer | nil}`:
  each Phrase says whether its first page was checked (`checked?:`), and
  `checked_share` is the percent of the Niche's Demand (counted as
  `Dirmoon.Phrases.Demand.total/1` counts it) its checked Phrases make, nil
  when the Niche has no Demand.
  """
  def niche_detail(%Run{id: run_id} = run, %Niche{run_id: run_id} = niche),
    do: niche_detail(run, niche, Phrases.judged_place(run))

  def niche_detail(%Run{id: run_id} = run, %Niche{id: niche_id, run_id: run_id} = niche, place) do
    assessments = Competition.assessments_for_run(run)
    run_phrases = Phrases.list_for_run(run, %{niche_id: niche_id})

    %{
      phrases: run_phrases |> Enum.map(&phrase_detail(&1, assessments)) |> Enum.sort_by(&volume_rank(&1, place)),
      first_pages: first_pages(run_phrases, assessments),
      best_position: best_position(run_phrases),
      quick_win_count: Enum.count(run_phrases, &Phrases.quick_win?(&1.current_position)),
      page: Pages.page_for_niche(niche),
      trend: Phrases.trend_for_niche(run, niche_id, place),
      checked_share: checked_share(run_phrases, %{assessments: assessments, place: place})
    }
  end

  defp checked_share(run_phrases, %{assessments: assessments, place: place}) do
    all = run_phrases |> Enum.map(&place_figures(&1, place)) |> Demand.total()

    checked =
      run_phrases
      |> Enum.filter(&Map.has_key?(assessments, &1.keyword_id))
      |> Enum.map(&place_figures(&1, place))
      |> Demand.total()

    if all > 0, do: round(checked * 100 / all)
  end

  defp place_figures(%{city_metrics: %{} = metrics}, :city), do: metrics_figures(metrics)
  defp place_figures(%{metrics: %{} = metrics}, place) when place in [:country, :world], do: metrics_figures(metrics)
  defp place_figures(_run_phrase, _place), do: %{volume: nil, cpc: nil, trend: nil}

  defp metrics_figures(metrics), do: %{volume: metrics.search_volume, cpc: metrics.cpc, trend: metrics.trend}

  @doc """
  The Demand below which a Niche of a run judged on `place` is a Skip
  (`config :dirmoon, Dirmoon.Niches`; a whole-world run uses the country
  cut-offs).
  """
  def skip_cut_off(place) do
    %{skip_below: skip_below} = cut_offs(place)
    skip_below
  end

  @doc """
  The Scope's Account's Niche with the given id, or nil (a malformed or
  foreign id is nil).
  """
  def get_niche(%Scope{} = scope, id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, niche_id} ->
        scope
        |> account_niches_query()
        |> where([niche: niche], niche.id == ^niche_id)
        |> Repo.one()

      :error ->
        nil
    end
  end

  @doc """
  The User picks a Niche to write a Brief for. In one transaction, with the
  run locked: the Niche is marked chosen, its page is created `:writing` (or
  a `:failed` one is set `:writing` again) and Step 8 is enqueued
  (`Dirmoon.Research.Pipeline.start_step/2`); subscribers to the page
  and, when Step 8 started, to the run are told once it commits.

  A Niche that already has a page that hasn't failed (being written,
  or written) returns that page and enqueues
  nothing. Otherwise a Niche of the run must be choosable now
  (`Dirmoon.Research.Run.choosable?/1`: Step 7 is done and the run isn't
  stopped, else `:run_not_ready`); the Niche must be proposed or chosen
  (`Niche.choosable?/1`, else `:not_choosable`); the run must be under its
  Research Cap for Briefs (`Dirmoon.Billing.brief_allowed?/1`, else
  `:brief_limit_reached`; writing a failed page again counts as a new Brief,
  since the failed one didn't count); no other page of the run
  may be `:writing` (else `:brief_in_progress`); and the run must be idle
  (`Dirmoon.Research.idle?/1`: not running, no Step 8 queued or
  running, else `:run_busy`).

  Returns `{:ok, page}` or
  `{:error, :not_found | :run_not_ready | :not_choosable | :brief_limit_reached | :brief_in_progress | :run_busy}`.
  """
  def choose(%Scope{} = scope, niche_id) do
    with %Niche{} = niche <- get_niche(scope, niche_id) || {:error, :not_found},
         {:ok, %{page: page, run: run, started?: started?}} <- Repo.transact(fn -> choose_in_locked_run(niche) end) do
      Pages.broadcast_page_updated(page)
      if started?, do: Research.broadcast_run_updated(run)
      {:ok, page}
    end
  end

  @doc """
  The User drops a proposed Niche.

  Returns `{:ok, niche}` or `{:error, :not_found | :not_rejectable}`.
  """
  def reject(%Scope{} = scope, niche_id) do
    with %Niche{id: id} <- get_niche(scope, niche_id) || {:error, :not_found} do
      Niche
      |> from(as: :niche)
      |> where([niche: niche], niche.id == ^id and niche.status == ^:proposed)
      |> select([niche: niche], niche)
      |> Repo.update_all(set: [status: :rejected, updated_at: DateTime.utc_now(:second)])
      |> case do
        {1, [rejected_niche]} -> {:ok, rejected_niche}
        {0, []} -> {:error, :not_rejectable}
      end
    end
  end

  defp account_niches_query(%Scope{account: account}) do
    Niche
    |> from(as: :niche)
    |> join(:inner, [niche: niche], run in assoc(niche, :run), as: :run)
    |> where([run: run], run.account_id == ^account.id)
  end

  defp choose_in_locked_run(%Niche{id: niche_id, run_id: run_id}) do
    run = Research.lock_run!(run_id)
    niche = Repo.get!(Niche, niche_id)

    case Pages.page_for_niche(niche) do
      %Page{status: :failed} = failed_page -> start_writing(run, %{niche: niche, page: failed_page})
      %Page{} = kept_page -> {:ok, %{page: kept_page, run: run, started?: false}}
      nil -> start_writing(run, %{niche: niche, page: nil})
    end
  end

  defp ensure_run_choosable(run) do
    if Run.choosable?(run), do: :ok, else: {:error, :run_not_ready}
  end

  defp ensure_run_idle(run) do
    if Research.idle?(run), do: :ok, else: {:error, :run_busy}
  end

  defp ensure_choosable(niche) do
    if Niche.choosable?(niche), do: :ok, else: {:error, :not_choosable}
  end

  defp ensure_brief_allowed(run) do
    if Billing.brief_allowed?(run), do: :ok, else: {:error, :brief_limit_reached}
  end

  defp ensure_no_brief_in_progress(run) do
    case Pages.writing_page_for_run(run) do
      nil -> :ok
      %Page{} -> {:error, :brief_in_progress}
    end
  end

  defp start_writing(run, %{niche: niche} = choice) do
    with :ok <- ensure_run_choosable(run),
         :ok <- ensure_choosable(niche),
         :ok <- ensure_brief_allowed(run),
         :ok <- ensure_no_brief_in_progress(run),
         :ok <- ensure_run_idle(run),
         {:ok, page} <- write_page(run, choice),
         {:ok, updated_run} <- Pipeline.start_step(run, @brief_step) do
      niche |> Ecto.Changeset.change(status: :chosen) |> Repo.update!()
      {:ok, %{page: page, run: updated_run, started?: true}}
    end
  end

  defp write_page(run, %{niche: niche, page: nil}), do: Pages.create_for_niche(run, niche)
  defp write_page(_run, %{page: %Page{status: :failed} = failed_page}), do: Pages.restart_writing(failed_page)

  defp pooled_first_page(keyword_ids, assessment_summaries) do
    case assessments_of(keyword_ids, assessment_summaries) do
      [] ->
        %{competition: nil, verdict: nil, beatable_share: nil, counts: nil}

      assessed ->
        labels = Enum.flat_map(assessed, & &1.labels)
        verdict = Competition.verdict(labels)

        %{
          competition: %{verdict: verdict, holders: Competition.holders(labels)},
          verdict: verdict,
          beatable_share: Competition.weak_share(labels),
          counts: Competition.first_page_counts(labels)
        }
    end
  end

  defp judged_place(run, []), do: Phrases.judged_place(run)
  defp judged_place(_run, [%{place: place} | _summaries]), do: place

  defp cut_offs(:city) do
    configured = Application.fetch_env!(:dirmoon, __MODULE__)
    %{skip_below: Keyword.fetch!(configured, :city_skip_below), many_from: Keyword.fetch!(configured, :city_many_from)}
  end

  defp cut_offs(place) when place in [:country, :world] do
    configured = Application.fetch_env!(:dirmoon, __MODULE__)
    %{skip_below: Keyword.fetch!(configured, :skip_below), many_from: Keyword.fetch!(configured, :many_from)}
  end

  defp volume_rank(phrase, :city), do: volume_rank(phrase.city_volume)
  defp volume_rank(phrase, place) when place in [:country, :world], do: volume_rank(phrase.volume)

  defp volume_rank(nil), do: {1, 0}
  defp volume_rank(volume), do: {0, -volume}

  defp assessments_of(keyword_ids, assessment_summaries) do
    keyword_ids
    |> Enum.map(&Map.get(assessment_summaries, &1))
    |> Enum.reject(&is_nil/1)
  end

  defp phrase_detail(run_phrase, assessment_summaries) do
    assessment = Map.get(assessment_summaries, run_phrase.keyword_id)

    %{
      id: run_phrase.id,
      phrase: run_phrase.phrase.phrase,
      volume: run_phrase.metrics && run_phrase.metrics.search_volume,
      city_volume: run_phrase.city_metrics && run_phrase.city_metrics.search_volume,
      cpc: run_phrase.metrics && run_phrase.metrics.cpc,
      currency: run_phrase.metrics && run_phrase.metrics.currency,
      holders: assessment && Competition.holders(assessment.labels),
      checked?: not is_nil(assessment),
      current_position: run_phrase.current_position,
      quick_win?: Phrases.quick_win?(run_phrase.current_position)
    }
  end

  defp first_pages(run_phrases, assessments) do
    for run_phrase <- run_phrases, assessment = Map.get(assessments, run_phrase.keyword_id) do
      %{
        id: run_phrase.id,
        phrase: run_phrase.phrase.phrase,
        results: Competition.first_page(assessment),
        map: Competition.map_businesses(assessment.serp_snapshot)
      }
    end
  end

  defp best_position(run_phrases) do
    run_phrases
    |> Enum.map(& &1.current_position)
    |> Enum.reject(&is_nil/1)
    |> Enum.min(Decimal, fn -> nil end)
  end

  defp delete_for_run(%Run{id: run_id}) do
    Niche
    |> from(as: :niche)
    |> where([niche: niche], niche.run_id == ^run_id)
    |> Repo.delete_all()
  end

  defp insert_niches(_run, []), do: []

  defp insert_niches(%Run{id: run_id}, niches) do
    now = DateTime.utc_now(:second)
    positioned_niches = Enum.with_index(niches, 1)

    {_count, inserted} =
      Repo.insert_all(
        Niche,
        Enum.map(positioned_niches, fn {niche, position} ->
          %{
            run_id: run_id,
            name: niche.name,
            intent: niche.intent,
            reading: niche.reading,
            status: :proposed,
            position: position,
            inserted_at: now,
            updated_at: now
          }
        end),
        returning: [:id, :position]
      )

    niche_ids_by_position = Map.new(inserted, &{&1.position, &1.id})

    Enum.map(positioned_niches, fn {niche, position} ->
      %{niche_id: Map.fetch!(niche_ids_by_position, position), phrase_ids: niche.phrase_ids}
    end)
  end
end
