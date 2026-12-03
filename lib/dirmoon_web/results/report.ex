defmodule DirmoonWeb.Results.Report do
  @moduledoc """
  Everything the results screen shows for a Research Run, assembled once as
  plain data for the signed-in results screen. It reads the
  run's own data and shared market data; it knows nothing about who asks,
  so what needs the Scope (the site's problems, `Dirmoon.SiteScans.report/2`)
  stays with the caller.

  `build/2` gives the four views; `put_lists/3` adds the long lists to a
  report built without them; `detail/2` gives one Niche's page.
  """

  alias Dirmoon.Format
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Niches.Recommendation
  alias Dirmoon.Phrases
  alias Dirmoon.PriceChecks
  alias Dirmoon.PriceChecks.PriceCheck
  alias Dirmoon.Research.Run
  alias Dirmoon.SiteScans
  alias DirmoonWeb.PageComparison
  alias DirmoonWeb.Results.Figures
  alias DirmoonWeb.RunDisplay

  @kept_rows_limit 500
  @lists [:kept_rows, :left_out_reasons]

  @doc """
  The report of `run`, with the long lists named in `lists` (by default
  both: `:kept_rows` for "What they type", at most #{@kept_rows_limit},
  and `:left_out_reasons` for "Searches I left out"); a list not asked for
  is empty.

  Returns a map:

    * `ready?` (boolean): whether the results are ready (`Run.results_ready?/1`);
    * `summaries`: every Niche's summary (`Dirmoon.Niches.list_summaries/1`),
      each with `site_page` (the address of the site's page for it, `nil`
      for none, `:unknown` when not known);
    * `niches_on_offer`: the summaries still on offer, in rank order;
    * `start_here` (summary or `nil`) and `start_here_id`;
    * `runners_up`: the Go and Harder ones after Start Here;
    * `skip_niches`: the Skip ones;
    * `answer`: the run's Answer (`Dirmoon.Niches.answer/2`), `nil` before
      the results are ready;
    * `counts`: `%{niches:, kept:, left_out:}`;
    * `kept_rows`: `[%{id:, phrase:, figures:, quick_win?:, note:}]`;
    * `left_out_reasons`: `[%{reason:, run_phrases:}]` (`Dirmoon.Phrases.left_out_by_reason/1`).
  """
  def build(%Run{} = run, lists \\ @lists) do
    run
    |> summary_report()
    |> put_lists(run, lists)
  end

  @doc """
  `report` (from `build/2` for `run`) with the long lists named in `lists`
  read; a list not named is left as it is. For a caller that decides which
  list it shows from the report itself.
  """
  def put_lists(report, %Run{} = run, lists) do
    %{
      report
      | kept_rows: if(:kept_rows in lists, do: kept_rows(run, report.summaries), else: report.kept_rows),
        left_out_reasons:
          if(:left_out_reasons in lists, do: Phrases.left_out_by_reason(run), else: report.left_out_reasons)
    }
  end

  @doc """
  One Niche's page: `summary` is its summary from `build/2` (its `niche`
  and `place`).

  Returns `%{detail:, price_check:, competitor_page_count:, page_comparison:}`:
  the Niche's detail (`Dirmoon.Niches.niche_detail/3`), its Price Check
  (`nil` when none was started), how many Competitor Pages a check would
  read, and the comparison of the site's page with theirs
  (`DirmoonWeb.PageComparison`).
  """
  def detail(%Run{} = run, %{niche: %Niche{} = niche, place: place}) do
    detail = Niches.niche_detail(run, niche, place)
    price_check = PriceChecks.get_for_niche(niche)

    %{
      detail: detail,
      price_check: price_check,
      competitor_page_count: length(PriceChecks.competitor_pages(detail.first_pages)),
      page_comparison: page_comparison(%{run: run, niche: niche, price_check: price_check})
    }
  end

  @doc "How often a Phrase is typed, from its Metrics (`nil` for none), in words."
  def typed_words(%{search_volume: volume}) when is_integer(volume),
    do: "typed #{Format.integer(volume)} #{Format.plural(volume, %{one: "time", other: "times"})} a month"

  def typed_words(_no_volume), do: "too few searches to measure"

  defp summary_report(run) do
    ready? = Run.results_ready?(run)
    site_pages = site_pages(run)
    summaries = run |> Niches.list_summaries() |> Enum.map(&Map.put(&1, :site_page, site_page(site_pages, &1.niche.id)))
    offered = Enum.filter(summaries, &Niche.choosable?(&1.niche))
    start_here = Recommendation.start_here(summaries)
    start_here_id = start_here && start_here.niche.id
    {worth, skip} = Enum.split_with(offered, &(&1.recommendation != :skip))
    phrase_counts = Phrases.count_kept_and_left_out(run)

    %{
      ready?: ready?,
      summaries: summaries,
      niches_on_offer: offered,
      start_here: start_here,
      start_here_id: start_here_id,
      runners_up: Enum.reject(worth, &(&1.niche.id == start_here_id)),
      skip_niches: skip,
      answer: if(ready?, do: Niches.answer(run, summaries)),
      counts: %{niches: length(offered), kept: phrase_counts.kept, left_out: phrase_counts.left_out},
      kept_rows: [],
      left_out_reasons: []
    }
  end

  defp kept_rows(run, summaries) do
    names = Map.new(summaries, &{&1.niche.id, &1.niche.name})
    place = judged_place(run, summaries)

    run
    |> Phrases.list_for_run(%{status: :kept, limit: @kept_rows_limit})
    |> Enum.map(&kept_row(&1, %{names: names, run: run, place: place}))
  end

  defp judged_place(_run, [%{place: place} | _summaries]), do: place
  defp judged_place(run, []), do: Phrases.judged_place(run)

  defp kept_row(run_phrase, %{names: names, run: run} = shown) do
    %{
      id: run_phrase.id,
      phrase: run_phrase.phrase.phrase,
      figures:
        "#{typed_figure(run_phrase, shown)} · ad click price: #{click_price_words(run_phrase.metrics)}" <>
          position_figure(run.mode, run_phrase.current_position),
      quick_win?: Phrases.quick_win?(run_phrase.current_position),
      note: niche_note(Map.get(names, run_phrase.cluster_id))
    }
  end

  # A run judged on its city says both counts, each with its place: the
  # Niches above count the city's searches, so the country's figure alone
  # would read as contradicting them.
  defp typed_figure(run_phrase, %{place: :city, run: run}) do
    "#{typed_words(run_phrase.metrics)} #{RunDisplay.place_phrase(:country, run)}, " <>
      "#{city_count(run_phrase.city_metrics)} #{RunDisplay.place_phrase(:city, run)}"
  end

  defp typed_figure(run_phrase, _country_or_world), do: typed_words(run_phrase.metrics)

  defp city_count(%{search_volume: volume}) when is_integer(volume), do: Format.integer(volume)
  defp city_count(_no_volume), do: "too few to measure"

  defp page_comparison(%{run: %Run{mode: :existing_site} = run, niche: niche, price_check: %PriceCheck{} = price_check}),
    do: PageComparison.build(%{run: run, price_check: price_check, site: SiteScans.niche_comparison(run, niche.id)})

  defp page_comparison(%{run: run}), do: PageComparison.build(%{run: run})

  defp site_pages(%Run{mode: :existing_site} = run), do: SiteScans.matched_pages_by_niche(run)
  defp site_pages(%Run{}), do: nil

  defp site_page(nil, _niche_id), do: :unknown

  defp site_page(site_pages, niche_id) do
    case Map.get(site_pages, niche_id) do
      [address | _more] -> address
      nil -> nil
    end
  end

  defp niche_note(nil), do: nil
  defp niche_note(niche_name), do: "Part of “#{niche_name}”"

  defp click_price_words(%{cpc: cpc, currency: currency}), do: Figures.click_price(cpc, currency)
  defp click_price_words(nil), do: Figures.click_price(nil, nil)

  defp position_figure(:existing_site, nil), do: " · your site doesn't show up"
  defp position_figure(:existing_site, position), do: " · your site's position #{Figures.position(position)}"
  defp position_figure(_mode, _position), do: ""
end
