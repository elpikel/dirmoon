defmodule Dirmoon.Phrases do
  @moduledoc """
  Phrases and their Metrics. Phrases (`keywords`) and Metrics
  (`keyword_metrics`) are shared market data stored once for all Accounts
  (ADR-0002); which Phrases a Research Run has, and what it decided about
  them, lives per run in `run_keywords`.
  """

  import Ecto.Query

  alias Dirmoon.JsonSafe
  alias Dirmoon.Phrases.Demand
  alias Dirmoon.Phrases.Metrics
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.Phrases.Rejection
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Repo
  alias Dirmoon.Research.Run
  alias Dirmoon.WebPage.WebAddress

  @insert_chunk_size 1000
  @metrics_max_age_days 30
  @missing_metrics_currency "USD"
  @quick_win_range 8..20

  @doc """
  Stores what Expansion returned for a run: upserts the shared Phrases, links
  them to the run and upserts their Metrics for the
  run's Market (`Run.market_location_code/1`: its country, or the whole world). `rows` are the keyword API's rows
  (`%{phrase:, search_volume:, cpc:, currency:, trend:, fetched_at:}`),
  possibly from several batches, each with the time its batch was really
  fetched; a Phrase listed twice is stored once (first row wins). A row
  replaces stored Metrics only when it was fetched later, so an older fetch
  never overwrites newer data nor makes it look fresh. Calling it again with
  the same rows changes nothing.

  Returns `{:ok, count}` with the number of distinct Phrases in `rows`.
  """
  def store_expansion(%Run{} = run, rows) when is_list(rows) do
    rows_by_phrase = distinct_rows_by_phrase(rows)

    Repo.transact(fn ->
      phrase_ids = upsert_phrases(Map.keys(rows_by_phrase), run.language_code)
      now = DateTime.utc_now(:second)

      rows_by_phrase
      |> Enum.map(fn {phrase, row} -> %{keyword_id: Map.fetch!(phrase_ids, phrase), row: row} end)
      |> upsert_metrics(Run.market_location_code(run), now)

      link_to_run(run, Map.values(phrase_ids), now)

      {:ok, map_size(rows_by_phrase)}
    end)
  end

  @doc """
  The run's Phrases with `phrase` preloaded, `metrics` set to the Metrics for
  the run's Market (its country, or the whole world) and `city_metrics` to the Metrics for the run's city
  location (`nil` when there is none, or the run has no city location),
  highest Market Volume first, then by text. One query.

  `filters` narrows the list: `status: :kept | :rejected`, `niche_id:` (the
  kept Phrases of that Niche), `kept_or_ranked: true` (the kept Phrases and
  any other the site has a Current Position address for) and `limit:` (at
  most that many).
  """
  def list_for_run(%Run{} = run, filters \\ %{}) when is_map(filters) do
    run
    |> list_query()
    |> filter_list(filters)
    |> Repo.all()
  end

  @doc """
  The run's kept Phrases that have no Metrics for `location_code` fetched in
  the last #{@metrics_max_age_days} days (by any run), oldest Phrase first.
  """
  def phrases_needing_metrics(%Run{id: run_id}, location_code) when is_integer(location_code) do
    fresh_since = DateTime.shift(DateTime.utc_now(:second), day: -@metrics_max_age_days)

    RunPhrase
    |> from(as: :run_phrase)
    |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
    |> join_location_metrics(location_code)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id and run_phrase.status == ^:kept)
    |> where([metrics: metrics], is_nil(metrics.id) or metrics.fetched_at < ^fresh_since)
    |> order_by([phrase: phrase], asc: phrase.id)
    |> select([phrase: phrase], phrase)
    |> Repo.all()
  end

  @doc """
  Stores the Metrics a search volumes request returned for `location_code`.
  `rows` (`%{phrase:, search_volume:, cpc:, currency:, trend:, fetched_at:}`)
  are matched to the asked `phrases` by normalised phrase; a row for a Phrase
  that wasn't asked is ignored, and an asked Phrase without a row gets an
  empty Metrics row fetched at `fetched_at`, so it isn't asked again while fresh.
  Same conditional upsert as `store_expansion/2`.

  Returns `{:ok, count}` with the number of asked Phrases.
  """
  def store_metrics(location_code, %{phrases: phrases, rows: rows, fetched_at: fetched_at})
      when is_integer(location_code) and is_list(phrases) and is_list(rows) do
    rows_by_phrase = distinct_rows_by_phrase(rows)
    asked_phrases = Enum.uniq_by(phrases, & &1.id)

    asked_phrases
    |> Enum.map(fn %Phrase{id: keyword_id, phrase: phrase} ->
      %{keyword_id: keyword_id, row: Map.get_lazy(rows_by_phrase, phrase, fn -> missing_row(phrase, fetched_at) end)}
    end)
    |> upsert_metrics(location_code, DateTime.utc_now(:second))

    {:ok, length(asked_phrases)}
  end

  @doc """
  The run's kept Phrases that are in a Niche, at most `limit`, highest
  Market Volume (`Run.market_location_code/1`) first, Phrases without a
  Volume last, then by text.
  """
  def top_kept_in_niches(%Run{id: run_id} = run, limit) when is_integer(limit) and limit > 0 do
    RunPhrase
    |> from(as: :run_phrase)
    |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
    |> join_location_metrics(Run.market_location_code(run))
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id and run_phrase.status == ^:kept)
    |> where([run_phrase: run_phrase], not is_nil(run_phrase.cluster_id))
    |> order_by([phrase: phrase, metrics: metrics], desc_nulls_last: metrics.search_volume, asc: phrase.phrase)
    |> limit(^limit)
    |> select([phrase: phrase], phrase)
    |> Repo.all()
  end

  @doc """
  The texts of the run's kept Phrases per Niche they are in, at most
  `per_niche` of each, in `list_for_run/2`'s order (highest Market Volume
  first, then by text). One query. A Niche without kept Phrases is absent.

  Returns `%{niche_id => [phrase text]}`.
  """
  def top_kept_by_niche(%Run{id: run_id} = run, per_niche) when is_integer(per_niche) and per_niche > 0 do
    ranked =
      RunPhrase
      |> from(as: :run_phrase)
      |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
      |> join_location_metrics(Run.market_location_code(run))
      |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id and run_phrase.status == ^:kept)
      |> where([run_phrase: run_phrase], not is_nil(run_phrase.cluster_id))
      |> select([run_phrase: run_phrase, phrase: phrase, metrics: metrics], %{
        niche_id: run_phrase.cluster_id,
        phrase: phrase.phrase,
        rank:
          over(row_number(),
            partition_by: run_phrase.cluster_id,
            order_by: [desc_nulls_last: metrics.search_volume, asc: phrase.phrase]
          )
      })

    ranked
    |> subquery()
    |> from(as: :ranked)
    |> where([ranked: ranked], ranked.rank <= ^per_niche)
    |> order_by([ranked: ranked], asc: ranked.niche_id, asc: ranked.rank)
    |> select([ranked: ranked], {ranked.niche_id, ranked.phrase})
    |> Repo.all()
    |> Enum.group_by(fn {niche_id, _phrase} -> niche_id end, fn {_niche_id, phrase} -> phrase end)
  end

  @doc """
  The market totals of the run's kept Phrases: the `place` the run is
  judged on, `:city` (`run.city_location_code`) when at least one kept
  Phrase of the run is searched in the city (a city Volume above 0), otherwise `:country`
  (`run.location_code`), or `:world` for a whole-world run (its worldwide
  Metrics, `Run.market_location_code/1`), and `by_niche` the totals in that place per Niche
  the Phrases are in. A Niche's `demand` is its Demand
  (`Dirmoon.Phrases.Demand.total/1`: near-identical Phrases counted once,
  missing Volumes as 0), `cpc` the Phrases' Volume-weighted average CPC over
  those that have one (the plain average when those Volumes sum to 0, nil
  when none has a CPC) and `keyword_ids` the Phrases' ids. A Niche without
  kept Phrases is absent from `by_niche`.

  Returns `%{place: :city | :country | :world, by_niche: %{niche_id => %{demand: integer, cpc: Decimal | nil, keyword_ids: [id]}}}`.
  """
  def market_totals(%Run{} = run) do
    kept_phrases = kept_phrase_metrics(run)
    place = place_judged_from(run, kept_phrases)

    by_niche =
      kept_phrases
      |> Enum.reject(&is_nil(&1.niche_id))
      |> Enum.group_by(& &1.niche_id)
      |> Map.new(fn {niche_id, niche_phrases} -> {niche_id, niche_market_totals(niche_phrases, place)} end)

    %{place: place, by_niche: by_niche}
  end

  @doc """
  The place the run is judged on, by the same rule as `market_totals/1`:
  `:city` when at least one kept Phrase of the run has a city Volume above 0,
  otherwise `:country`, and `:world` for a whole-world run. One query
  asking whether such a Phrase exists; none for a run without a city
  location.
  """
  def judged_place(%Run{city_location_code: city_location_code} = run) do
    cond do
      Run.whole_world?(run) -> :world
      is_nil(city_location_code) -> :country
      true -> city_or_country(run)
    end
  end

  @doc """
  What the run's Answer says about the kept Phrases of the Niches with
  `niche_ids` (the Niches on offer) in `place`: how many there are (`kept`)
  and the `most_typed` one with its Volume, CPC and currency there (ties by
  text; nil when none is searched there at least once). One query, reading
  only that place's Metrics.

  Returns `%{kept: integer, most_typed: %{phrase: String.t(), volume: integer, cpc: Decimal | nil, currency: String.t()} | nil}`.
  """
  def kept_overview(%Run{} = run, %{place: place, niche_ids: niche_ids}) when is_list(niche_ids) do
    run
    |> run_phrases_query()
    |> only_kept()
    |> where([run_phrase: run_phrase], run_phrase.cluster_id in ^niche_ids)
    |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
    |> join_location_metrics(place_location_code(run, place))
    |> order_by([phrase: phrase, metrics: metrics], desc_nulls_last: metrics.search_volume, asc: phrase.phrase)
    |> limit(1)
    |> select([run_phrase: run_phrase, phrase: phrase, metrics: metrics], %{
      kept: over(count(run_phrase.id)),
      phrase: phrase.phrase,
      volume: metrics.search_volume,
      cpc: metrics.cpc,
      currency: metrics.currency
    })
    |> Repo.one()
    |> overview()
  end

  @doc """
  The Niche's monthly searches in `place` (the place the run is judged on,
  `judged_place/1`), summed over its kept Phrases with near-identical ones
  counted once (`Dirmoon.Phrases.Demand.trend/1`), oldest month first; an
  empty list when none of them has monthly figures. One query, reading only
  that Niche's Phrases.

  Returns `[%{year: integer, month: integer, volume: integer}]`.
  """
  def trend_for_niche(%Run{} = run, niche_id, place) when place in [:city, :country, :world] do
    run
    |> run_phrases_query()
    |> only_kept()
    |> where([run_phrase: run_phrase], run_phrase.cluster_id == ^niche_id)
    |> join_location_metrics(place_location_code(run, place))
    |> select([metrics: metrics], %{volume: metrics.search_volume, cpc: metrics.cpc, trend: metrics.trend})
    |> Repo.all()
    |> Demand.trend()
  end

  @doc """
  How many of the run's Phrases are kept, and how many it read and left
  out: Rejected Phrases but those `Dirmoon.Phrases.Rejection` says are not
  shown as left out (beyond Step 4's limit, or sent as another form).

  Returns `%{kept: count, left_out: count}`.
  """
  def count_kept_and_left_out(%Run{} = run) do
    %{kept: count_kept_for_run(run), left_out: run |> run_phrases_query() |> only_left_out() |> Repo.aggregate(:count)}
  end

  @doc """
  The Phrases the run read and left out (`count_kept_and_left_out/1`),
  grouped by `Dirmoon.Phrases.Rejection.heading/1` of their reason, the
  largest group first, then by reason; each group's Phrases as
  `list_for_run/2` orders and loads them.

  Returns `[%{reason: String.t(), run_phrases: [RunPhrase]}]`.
  """
  def left_out_by_reason(%Run{} = run) do
    run
    |> list_query()
    |> only_left_out()
    |> Repo.all()
    |> Enum.group_by(&Rejection.heading(&1.rejection_reason))
    |> Enum.map(fn {reason, run_phrases} -> %{reason: reason, run_phrases: run_phrases} end)
    |> Enum.sort_by(&{-length(&1.run_phrases), &1.reason})
  end

  @doc "How many Phrases the run has."
  def count_for_run(%Run{id: run_id}) do
    RunPhrase
    |> from(as: :run_phrase)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id)
    |> Repo.aggregate(:count)
  end

  @doc "How many Phrases the run kept."
  def count_kept_for_run(%Run{id: run_id}) do
    RunPhrase
    |> from(as: :run_phrase)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id and run_phrase.status == ^:kept)
    |> Repo.aggregate(:count)
  end

  @doc """
  Undoes Step 4's decisions for the run: every Phrase of the run is kept
  again, without a reason and without a Niche.
  """
  def clear_grouping(%Run{} = run) do
    run
    |> run_phrases_query()
    |> Repo.update_all(
      set: [status: :kept, rejection_reason: nil, cluster_id: nil, updated_at: DateTime.utc_now(:second)]
    )

    :ok
  end

  @doc """
  Puts the run's Phrases with the given RunPhrase ids into the Niche. Ids of
  other runs' Phrases change nothing. Returns how many Phrases were assigned.
  """
  def assign_to_niche(%Run{} = run, %{niche_id: niche_id, phrase_ids: phrase_ids}) when is_list(phrase_ids) do
    {count, _rows} =
      run
      |> run_phrases_query()
      |> where([run_phrase: run_phrase], run_phrase.id in ^phrase_ids)
      |> Repo.update_all(set: [cluster_id: niche_id, updated_at: DateTime.utc_now(:second)])

    count
  end

  @doc """
  Makes the run's Phrases with the given RunPhrase ids Rejected Phrases with
  the reason. Ids of other runs' Phrases change nothing. Returns how many
  Phrases were rejected.
  """
  def reject(%Run{} = run, %{phrase_ids: phrase_ids, reason: reason}) when is_list(phrase_ids) and is_binary(reason) do
    {count, _rows} =
      run
      |> run_phrases_query()
      |> where([run_phrase: run_phrase], run_phrase.id in ^phrase_ids)
      |> reject_all(reason)

    count
  end

  @doc """
  Makes the run's kept Phrases with the given Phrase ids (`keyword_id`)
  Rejected Phrases with the reason, out of their Niche. Phrases of other
  runs, and Phrases already rejected, change nothing. Returns how many
  Phrases were rejected.
  """
  def reject_kept(%Run{} = run, %{keyword_ids: keyword_ids, reason: reason})
      when is_list(keyword_ids) and is_binary(reason) do
    {count, _rows} =
      run
      |> run_phrases_query()
      |> only_kept()
      |> where([run_phrase: run_phrase], run_phrase.keyword_id in ^keyword_ids)
      |> reject_all(reason)

    count
  end

  @doc """
  Rejects, with the reason, every kept Phrase of the run that isn't in a
  Niche. Returns how many Phrases were rejected.
  """
  def reject_ungrouped(%Run{} = run, reason) when is_binary(reason) do
    {count, _rows} =
      run
      |> run_phrases_query()
      |> where([run_phrase: run_phrase], run_phrase.status == ^:kept and is_nil(run_phrase.cluster_id))
      |> reject_all(reason)

    count
  end

  @doc """
  The Current Positions on which a Phrase is cheapest to push up.
  """
  def quick_win_range, do: @quick_win_range

  @doc """
  Whether a Current Position makes its Phrase a Quick Win: it lies within
  `quick_win_range/0`. A Phrase without a position is not one.
  """
  def quick_win?(nil), do: false

  def quick_win?(%Decimal{} = position) do
    Decimal.compare(position, @quick_win_range.first) != :lt and Decimal.compare(position, @quick_win_range.last) != :gt
  end

  @doc """
  Sets the run's Current Positions from `rows` (`%{phrase:, position:}`,
  optionally with the `url:` that ranks, kept only when it is a web address
  `Dirmoon.WebPage.WebAddress` accepts): each row is matched to the run's
  Phrases (kept or rejected) by normalised text, a Phrase listed twice keeps
  its best position and that row's address, and the position is stored
  rounded to one decimal. The run's other Phrases lose any earlier position
  and address, so running it again replaces the previous positions.

  Returns `{:ok, %{matched: count, quick_wins: count}}`, quick wins being the
  matched Phrases within `quick_win_range/0`.
  """
  def store_current_positions(%Run{} = run, rows) when is_list(rows) do
    best_positions = best_positions_by_phrase(rows)

    Repo.transact(fn ->
      run
      |> run_phrases_query()
      |> where([run_phrase: run_phrase], not is_nil(run_phrase.current_position))
      |> Repo.update_all(set: [current_position: nil, current_position_url: nil, updated_at: DateTime.utc_now(:second)])

      stored_positions = update_current_positions(run, best_positions)

      {:ok, %{matched: length(stored_positions), quick_wins: Enum.count(stored_positions, &quick_win?/1)}}
    end)
  end

  defp kept_phrase_metrics(%Run{} = run) do
    run
    |> run_phrases_query()
    |> only_kept()
    |> join_location_metrics(Run.market_location_code(run))
    |> select([run_phrase: run_phrase, metrics: metrics], %{
      niche_id: run_phrase.cluster_id,
      keyword_id: run_phrase.keyword_id,
      market: %{volume: metrics.search_volume, cpc: metrics.cpc, trend: metrics.trend}
    })
    |> merge_city_figures(run)
    |> Repo.all()
  end

  defp only_kept(query), do: where(query, [run_phrase: run_phrase], run_phrase.status == ^:kept)

  defp only_left_out(query) do
    not_left_out_reasons = Rejection.not_left_out_reasons()

    Enum.reduce(
      Rejection.not_left_out_beginnings(),
      where(
        query,
        [run_phrase: run_phrase],
        run_phrase.status == ^:rejected and run_phrase.rejection_reason not in ^not_left_out_reasons
      ),
      fn beginning, filtered ->
        where(filtered, [run_phrase: run_phrase], not like(run_phrase.rejection_reason, ^"#{beginning}%"))
      end
    )
  end

  defp place_location_code(%Run{city_location_code: city_location_code}, :city), do: city_location_code
  defp place_location_code(%Run{} = run, _country_or_world), do: Run.market_location_code(run)

  defp merge_city_figures(query, %Run{city_location_code: nil}) do
    select_merge(query, %{city: nil})
  end

  defp merge_city_figures(query, %Run{city_location_code: city_location_code}) do
    query
    |> join(:left, [run_phrase: run_phrase], city_metrics in Metrics,
      as: :city_metrics,
      on: city_metrics.keyword_id == run_phrase.keyword_id and city_metrics.location_code == ^city_location_code
    )
    |> select_merge([city_metrics: city_metrics], %{
      city: %{volume: city_metrics.search_volume, cpc: city_metrics.cpc, trend: city_metrics.trend}
    })
  end

  defp city_or_country(%Run{city_location_code: city_location_code} = run) do
    city_searched =
      run
      |> run_phrases_query()
      |> only_kept()
      |> join_location_metrics(city_location_code)
      |> where([metrics: metrics], metrics.search_volume > 0)

    if Repo.exists?(city_searched), do: :city, else: :country
  end

  defp place_judged_from(run, kept_phrases) do
    cond do
      Run.whole_world?(run) -> :world
      Enum.any?(kept_phrases, &city_volume?/1) -> :city
      true -> :country
    end
  end

  defp city_volume?(%{city: %{volume: volume}}) when is_integer(volume) and volume > 0, do: true
  defp city_volume?(_kept_phrase), do: false

  defp overview(nil), do: %{kept: 0, most_typed: nil}

  defp overview(%{kept: kept, volume: volume} = top) when is_integer(volume) and volume > 0 do
    %{kept: kept, most_typed: Map.take(top, [:phrase, :volume, :cpc, :currency])}
  end

  defp overview(%{kept: kept}), do: %{kept: kept, most_typed: nil}

  defp niche_market_totals(niche_phrases, place) do
    figures = Enum.map(niche_phrases, &place_figures(&1, place))

    %{
      demand: Demand.total(figures),
      cpc: volume_weighted_cpc(figures),
      keyword_ids: Enum.map(niche_phrases, & &1.keyword_id)
    }
  end

  defp place_figures(%{city: city_figures}, :city), do: city_figures
  defp place_figures(%{market: market_figures}, _country_or_world), do: market_figures

  defp volume_weighted_cpc(figures) do
    figures
    |> Enum.reject(&is_nil(&1.cpc))
    |> Enum.map(&%{volume: &1.volume || 0, cpc: &1.cpc})
    |> weighted_average_cpc()
  end

  defp weighted_average_cpc([]), do: nil

  defp weighted_average_cpc(priced) do
    case priced |> Enum.map(& &1.volume) |> Enum.sum() do
      0 ->
        priced |> Enum.map(& &1.cpc) |> Enum.reduce(&Decimal.add/2) |> Decimal.div(length(priced))

      total_volume ->
        priced
        |> Enum.map(&Decimal.mult(&1.cpc, &1.volume))
        |> Enum.reduce(&Decimal.add/2)
        |> Decimal.div(total_volume)
    end
  end

  defp best_positions_by_phrase(rows) do
    rows
    |> Enum.map(
      &%{
        phrase: Phrase.normalise(&1.phrase),
        position: rounded_position(&1.position),
        url: web_address(Map.get(&1, :url))
      }
    )
    |> Enum.reject(&(&1.phrase == ""))
    |> Enum.group_by(& &1.phrase)
    |> Map.new(fn {phrase, positions} -> {phrase, Enum.min_by(positions, & &1.position, Decimal)} end)
  end

  defp web_address(url) when is_binary(url), do: if(WebAddress.acceptable?(url), do: url)
  defp web_address(_missing), do: nil

  defp rounded_position(position) when is_integer(position), do: position |> Decimal.new() |> Decimal.round(1)
  defp rounded_position(position) when is_float(position), do: position |> Decimal.from_float() |> Decimal.round(1)

  defp update_current_positions(_run, positions) when map_size(positions) == 0, do: []

  defp update_current_positions(run, positions) do
    now = DateTime.utc_now(:second)

    {_count, stored_positions} =
      run
      |> run_phrases_query()
      |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
      |> join(
        :inner,
        [phrase: phrase],
        position in fragment(
          "SELECT * FROM unnest(?::text[], ?::numeric[], ?::text[]) AS position(phrase, position, url)",
          ^Map.keys(positions),
          ^Enum.map(Map.values(positions), & &1.position),
          ^Enum.map(Map.values(positions), & &1.url)
        ),
        as: :position,
        on: position.phrase == phrase.phrase
      )
      |> update([position: position],
        set: [current_position: position.position, current_position_url: position.url, updated_at: ^now]
      )
      |> select([run_phrase: run_phrase], run_phrase.current_position)
      |> Repo.update_all([])

    stored_positions
  end

  defp run_phrases_query(%Run{id: run_id}) do
    RunPhrase
    |> from(as: :run_phrase)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id)
  end

  defp reject_all(query, reason) do
    Repo.update_all(query,
      set: [status: :rejected, rejection_reason: reason, cluster_id: nil, updated_at: DateTime.utc_now(:second)]
    )
  end

  defp list_query(%Run{id: run_id} = run) do
    RunPhrase
    |> from(as: :run_phrase)
    |> join(:inner, [run_phrase: run_phrase], phrase in assoc(run_phrase, :phrase), as: :phrase)
    |> join_location_metrics(Run.market_location_code(run))
    |> merge_city_metrics(run)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run_id)
    |> order_by([phrase: phrase, metrics: metrics], desc_nulls_last: metrics.search_volume, asc: phrase.phrase)
    |> preload([phrase: phrase], phrase: phrase)
    |> select_merge([metrics: metrics], %{metrics: metrics})
  end

  defp filter_list(query, filters) do
    Enum.reduce(filters, query, fn
      {:status, status}, filtered ->
        where(filtered, [run_phrase: run_phrase], run_phrase.status == ^status)

      {:niche_id, niche_id}, filtered ->
        where(filtered, [run_phrase: run_phrase], run_phrase.cluster_id == ^niche_id and run_phrase.status == ^:kept)

      {:kept_or_ranked, true}, filtered ->
        where(
          filtered,
          [run_phrase: run_phrase],
          run_phrase.status == ^:kept or not is_nil(run_phrase.current_position_url)
        )

      {:limit, count}, filtered ->
        limit(filtered, ^count)
    end)
  end

  defp join_location_metrics(query, location_code) do
    join(query, :left, [run_phrase: run_phrase], metrics in Metrics,
      as: :metrics,
      on: metrics.keyword_id == run_phrase.keyword_id and metrics.location_code == ^location_code
    )
  end

  defp merge_city_metrics(query, %Run{city_location_code: nil}) do
    select_merge(query, %{city_metrics: nil})
  end

  defp merge_city_metrics(query, %Run{city_location_code: city_location_code}) do
    query
    |> join(:left, [run_phrase: run_phrase], city_metrics in Metrics,
      as: :city_metrics,
      on: city_metrics.keyword_id == run_phrase.keyword_id and city_metrics.location_code == ^city_location_code
    )
    |> select_merge([city_metrics: city_metrics], %{city_metrics: city_metrics})
  end

  defp missing_row(phrase, fetched_at) do
    %{
      phrase: phrase,
      search_volume: nil,
      cpc: nil,
      currency: @missing_metrics_currency,
      trend: [],
      fetched_at: fetched_at
    }
  end

  defp distinct_rows_by_phrase(rows) do
    rows
    |> Enum.filter(&is_binary(&1.phrase))
    |> Enum.map(&%{&1 | phrase: Phrase.normalise(&1.phrase)})
    |> Enum.reject(&(&1.phrase == ""))
    |> Enum.uniq_by(& &1.phrase)
    |> Map.new(&{&1.phrase, &1})
  end

  defp upsert_phrases([], _language_code), do: %{}

  defp upsert_phrases(phrases, language_code) do
    now = DateTime.utc_now(:second)

    phrases
    |> Enum.sort()
    |> Enum.map(&%{phrase: &1, language_code: language_code, inserted_at: now, updated_at: now})
    |> insert_in_chunks(Phrase, on_conflict: :nothing, conflict_target: [:phrase, :language_code])

    Phrase
    |> from(as: :phrase)
    |> where([phrase: phrase], phrase.language_code == ^language_code and phrase.phrase in ^phrases)
    |> select([phrase: phrase], {phrase.phrase, phrase.id})
    |> Repo.all()
    |> Map.new()
  end

  defp upsert_metrics(entries, location_code, now) do
    entries
    |> Enum.sort_by(& &1.keyword_id)
    |> Enum.map(fn %{keyword_id: keyword_id, row: row} ->
      %{
        keyword_id: keyword_id,
        location_code: location_code,
        search_volume: row.search_volume,
        cpc: row.cpc,
        currency: row.currency,
        trend: JsonSafe.encode(row.trend),
        fetched_at: row.fetched_at,
        raw: row |> Map.delete(:fetched_at) |> JsonSafe.encode(),
        inserted_at: now,
        updated_at: now
      }
    end)
    |> insert_in_chunks(Metrics, on_conflict: replace_older_metrics(), conflict_target: [:keyword_id, :location_code])
  end

  defp replace_older_metrics do
    Metrics
    |> from(as: :metrics)
    |> where([metrics: metrics], metrics.fetched_at < fragment("EXCLUDED.fetched_at"))
    |> update(
      set: [
        search_volume: fragment("EXCLUDED.search_volume"),
        cpc: fragment("EXCLUDED.cpc"),
        currency: fragment("EXCLUDED.currency"),
        trend: fragment("EXCLUDED.monthly_searches"),
        fetched_at: fragment("EXCLUDED.fetched_at"),
        raw: fragment("EXCLUDED.raw"),
        updated_at: fragment("EXCLUDED.updated_at")
      ]
    )
  end

  defp link_to_run(%Run{id: run_id}, phrase_ids, now) do
    phrase_ids
    |> Enum.map(&%{run_id: run_id, keyword_id: &1, status: :kept, inserted_at: now, updated_at: now})
    |> insert_in_chunks(RunPhrase, on_conflict: :nothing, conflict_target: [:run_id, :keyword_id])
  end

  defp insert_in_chunks(entries, schema, options) do
    entries
    |> Enum.chunk_every(@insert_chunk_size)
    |> Enum.each(&Repo.insert_all(schema, &1, options))
  end
end
