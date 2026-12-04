defmodule Dirmoon.PhrasesTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Countable
  alias Dirmoon.Phrases.Metrics
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.Phrases.Rejection
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research.Run

  test "expansion rows are stored as normalised shared phrases linked to the run" do
    run = insert(:run)
    other_text = unique_phrase_text("hotel dla kota")

    assert {:ok, 2} = Phrases.store_expansion(run, [row("  Hotel   dla PSÓW ", 320), row(other_text, 90)])

    assert Phrase |> Repo.all() |> Enum.map(& &1.phrase) |> Enum.sort() == Enum.sort([other_text, "hotel dla psów"])

    assert [%RunPhrase{status: :kept}, %RunPhrase{status: :kept}] =
             RunPhrase
             |> from(as: :run_phrase)
             |> where([run_phrase: run_phrase], run_phrase.run_id == ^run.id)
             |> Repo.all()
  end

  test "a phrase listed twice in the rows is stored once with the first row's volume" do
    run = insert(:run)
    text = unique_phrase_text("hotel dla psów")

    assert {:ok, 1} = Phrases.store_expansion(run, [row(text, 320), row(String.upcase(text), 10)])

    assert [%Metrics{search_volume: 320}] = Repo.all(Metrics)
    assert Phrases.count_for_run(run) == 1
  end

  test "storing the same rows twice duplicates nothing" do
    run = insert(:run)
    rows = [row(unique_phrase_text("hotel dla psów"), 320), row(unique_phrase_text("hotel dla kota"), 90)]

    {:ok, 2} = Phrases.store_expansion(run, rows)
    assert {:ok, 2} = Phrases.store_expansion(run, rows)

    assert Repo.aggregate(Phrase, :count) == 2
    assert Repo.aggregate(Metrics, :count) == 2
    assert Phrases.count_for_run(run) == 2
  end

  test "a newer fetch replaces older metrics of the phrase for the same location" do
    stored =
      insert(:metrics, location_code: 2616, search_volume: 10, cpc: Decimal.new("0.10"), fetched_at: days_ago(40))

    run = insert(:run, location_code: 2616, language_code: stored.phrase.language_code)
    fetched_at = days_ago(1)

    {:ok, 1} =
      Phrases.store_expansion(run, [
        %{row(stored.phrase.phrase, 500) | cpc: Decimal.new("2.00"), fetched_at: fetched_at}
      ])

    assert [%Metrics{id: metrics_id, search_volume: 500, cpc: cpc, fetched_at: ^fetched_at}] = Repo.all(Metrics)
    assert metrics_id == stored.id
    assert Decimal.equal?(cpc, Decimal.new("2.00"))
  end

  test "an older fetch neither replaces newer metrics nor refreshes its fetch time" do
    newer_fetched_at = days_ago(1)
    stored = insert(:metrics, location_code: 2616, search_volume: 10, fetched_at: newer_fetched_at)
    run = insert(:run, location_code: 2616, language_code: stored.phrase.language_code)

    {:ok, 1} = Phrases.store_expansion(run, [%{row(stored.phrase.phrase, 500) | fetched_at: days_ago(40)}])

    assert [%Metrics{search_volume: 10, fetched_at: ^newer_fetched_at}] = Repo.all(Metrics)
    assert Phrases.count_for_run(run) == 1
  end

  test "shared phrases and metrics hold nothing that identifies the run" do
    run = insert(:run, description: "Opis firmy, który nie może trafić do danych wspólnych")

    {:ok, 1} = Phrases.store_expansion(run, [row(unique_phrase_text("hotel dla psów"), 320)])

    refute :fields |> Phrase.__schema__() |> Enum.concat(Metrics.__schema__(:fields)) |> Enum.member?(:run_id)
    refute inspect(Repo.all(Phrase)) =~ run.description
    refute inspect(Repo.all(Metrics)) =~ run.description
  end

  test "the run's phrases are listed with their country volume, highest volume first and missing volumes last" do
    run = insert(:run, location_code: 2616)
    other_run = insert(:run, location_code: 2616)
    small = unique_phrase_text("mała fraza")
    without_volume = unique_phrase_text("bez wolumenu")
    large = unique_phrase_text("duża fraza")

    {:ok, 3} = Phrases.store_expansion(run, [row(small, 15), row(without_volume, nil), row(large, 900)])

    {:ok, 1} = Phrases.store_expansion(other_run, [row(unique_phrase_text("cudza fraza"), 5000)])

    assert [
             %RunPhrase{phrase: %Phrase{phrase: ^large}, metrics: %Metrics{search_volume: 900, location_code: 2616}},
             %RunPhrase{phrase: %Phrase{phrase: ^small}, metrics: %Metrics{search_volume: 15}},
             %RunPhrase{phrase: %Phrase{phrase: ^without_volume}, metrics: %Metrics{search_volume: nil}}
           ] = Phrases.list_for_run(run)
  end

  test "a phrase with no volume for the run's country is listed without a volume" do
    run_phrase = insert(:run_phrase)
    insert(:metrics, phrase: run_phrase.phrase, location_code: run_phrase.run.location_code + 1)

    assert [%RunPhrase{metrics: nil}] = Phrases.list_for_run(run_phrase.run)
  end

  test "the run's phrases are counted" do
    run = insert(:run)
    insert(:run_phrase, run: run)
    insert(:run_phrase, run: run)
    insert(:run_phrase)

    assert Phrases.count_for_run(run) == 2
  end

  test "a run phrase also lists its city volume when the run has a city location" do
    run = insert(:run, location_code: 2616, city: "Gdańsk", city_location_code: 1_000_123)
    run_phrase = insert(:run_phrase, run: run)
    insert(:metrics, phrase: run_phrase.phrase, location_code: 2616, search_volume: 300)
    insert(:metrics, phrase: run_phrase.phrase, location_code: 1_000_123, search_volume: 30)

    assert [%RunPhrase{metrics: %Metrics{search_volume: 300}, city_metrics: %Metrics{search_volume: 30}}] =
             Phrases.list_for_run(run)
  end

  test "a run phrase has no city volume when the run has no city location" do
    run_phrase = insert(:run_phrase)
    insert(:metrics, phrase: run_phrase.phrase, location_code: run_phrase.run.location_code)

    assert [%RunPhrase{metrics: %Metrics{}, city_metrics: nil}] = Phrases.list_for_run(run_phrase.run)
  end

  test "phrases needing metrics are the run's kept phrases without metrics fetched in the last 30 days" do
    run = insert(:run, location_code: 2616)
    missing = insert(:run_phrase, run: run)
    stale = insert(:run_phrase, run: run)
    fresh = insert(:run_phrase, run: run)
    other_location = insert(:run_phrase, run: run)
    insert(:run_phrase, run: run, status: :rejected)
    insert(:run_phrase)
    insert(:metrics, phrase: stale.phrase, location_code: 2616, fetched_at: days_ago(31))
    insert(:metrics, phrase: fresh.phrase, location_code: 2616, fetched_at: days_ago(29))
    insert(:metrics, phrase: other_location.phrase, location_code: 1_000_123, fetched_at: days_ago(1))

    assert Enum.map(Phrases.phrases_needing_metrics(run, 2616), & &1.id) ==
             [missing.keyword_id, stale.keyword_id, other_location.keyword_id]
  end

  test "stored metrics are matched to the asked phrases by normalised phrase and missing ones are stored empty" do
    returned = insert(:phrase)
    missing = insert(:phrase)
    fetched_at = days_ago(1)

    assert {:ok, 2} =
             Phrases.store_metrics(1_000_123, %{
               phrases: [returned, missing],
               rows: [
                 %{row(" " <> String.upcase(returned.phrase), 40) | fetched_at: fetched_at},
                 row(unique_phrase_text("fraza spoza zapytania"), 9)
               ],
               fetched_at: fetched_at
             })

    assert %Metrics{search_volume: 40, fetched_at: ^fetched_at} =
             Repo.get_by!(Metrics, keyword_id: returned.id, location_code: 1_000_123)

    assert %Metrics{search_volume: nil, cpc: nil, fetched_at: ^fetched_at} =
             Repo.get_by!(Metrics, keyword_id: missing.id, location_code: 1_000_123)

    assert Repo.aggregate(Metrics, :count) == 2
  end

  test "expansion rows store the same phrases and volumes whatever order they arrive in" do
    run = insert(:run, location_code: 2616)
    volumes_by_text = Map.new([30, 10, 20], &{unique_phrase_text("fraza w kolejności"), &1})
    rows = Enum.sort_by(volumes_by_text, fn {_text, search_volume} -> search_volume end, :desc)

    assert {:ok, 3} =
             Phrases.store_expansion(run, Enum.map(rows, fn {text, search_volume} -> row(text, search_volume) end))

    assert stored_volumes_by_text(2616) == volumes_by_text
    assert Phrases.count_for_run(run) == 3
  end

  test "search volume rows store the same volumes whatever order the phrases and rows arrive in" do
    phrases = insert_list(3, :phrase)
    fetched_at = days_ago(1)

    volumes_by_text =
      phrases |> Enum.zip([30, 10, 20]) |> Map.new(fn {phrase, search_volume} -> {phrase.phrase, search_volume} end)

    assert {:ok, 3} =
             Phrases.store_metrics(1_000_123, %{
               phrases: Enum.reverse(phrases),
               rows: Enum.map(Enum.sort(Map.keys(volumes_by_text), :desc), &row(&1, Map.fetch!(volumes_by_text, &1))),
               fetched_at: fetched_at
             })

    assert stored_volumes_by_text(1_000_123) == volumes_by_text
  end

  test "the run's kept phrases are counted" do
    run = insert(:run)
    insert(:run_phrase, run: run)
    insert(:run_phrase, run: run, status: :rejected)

    assert Phrases.count_kept_for_run(run) == 1
  end

  test "phrases assigned to a niche point at it and only the run's own phrases change" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    run_phrase = insert(:run_phrase, run: run)
    other_run_phrase = insert(:run_phrase)

    assert Phrases.assign_to_niche(run, %{niche_id: niche.id, phrase_ids: [run_phrase.id, other_run_phrase.id]}) == 1

    assert Repo.get!(RunPhrase, run_phrase.id).cluster_id == niche.id
    assert Repo.get!(RunPhrase, other_run_phrase.id).cluster_id == nil
  end

  test "rejected phrases get the rejected status and the reason, only in the run" do
    run = insert(:run)
    run_phrase = insert(:run_phrase, run: run)
    other_run_phrase = insert(:run_phrase)

    assert Phrases.reject(run, %{phrase_ids: [run_phrase.id, other_run_phrase.id], reason: "inna branża"}) == 1

    assert %RunPhrase{status: :rejected, rejection_reason: "inna branża"} = Repo.get!(RunPhrase, run_phrase.id)
    assert %RunPhrase{status: :kept, rejection_reason: nil} = Repo.get!(RunPhrase, other_run_phrase.id)
  end

  test "kept phrases without a niche are rejected with the given reason" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    grouped = insert(:run_phrase, run: run, niche: niche)
    ungrouped = insert(:run_phrase, run: run)
    already_rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "inna branża")

    assert Phrases.reject_ungrouped(run, "left out by the model") == 1

    assert Repo.get!(RunPhrase, grouped.id).status == :kept
    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model"} = Repo.get!(RunPhrase, ungrouped.id)
    assert %RunPhrase{rejection_reason: "inna branża"} = Repo.get!(RunPhrase, already_rejected.id)
  end

  test "clearing the grouping puts every phrase of the run back to kept without a niche" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    grouped = insert(:run_phrase, run: run, niche: niche)
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "inna branża")
    other_run_rejected = insert(:run_phrase, status: :rejected, rejection_reason: "inna branża")

    Phrases.clear_grouping(run)

    assert %RunPhrase{status: :kept, cluster_id: nil} = Repo.get!(RunPhrase, grouped.id)
    assert %RunPhrase{status: :kept, rejection_reason: nil} = Repo.get!(RunPhrase, rejected.id)
    assert Repo.get!(RunPhrase, other_run_rejected.id).status == :rejected
  end

  test "current positions are set on the run's phrases matched by normalised text, rounded to one decimal" do
    run = insert(:run)
    phrase = insert(:phrase, phrase: unique_phrase_text("adwokat rozwód"))
    run_phrase = insert(:run_phrase, run: run, phrase: phrase)
    other = insert(:run_phrase, run: run)
    query = "  " <> String.upcase(phrase.phrase) <> "  "

    assert {:ok, %{matched: 1, quick_wins: 1}} =
             Phrases.store_current_positions(run, [%{phrase: query, position: 9.46}])

    assert Decimal.equal?(Repo.get!(RunPhrase, run_phrase.id).current_position, Decimal.new("9.5"))
    assert Repo.get!(RunPhrase, other.id).current_position == nil
  end

  test "only positions from 8 to 20 count as quick wins" do
    run = insert(:run)
    [top, low_edge, high_edge, far] = Enum.map(1..4, fn _index -> insert(:run_phrase, run: run) end)

    rows = [
      %{phrase: top.phrase.phrase, position: 7.9},
      %{phrase: low_edge.phrase.phrase, position: 8},
      %{phrase: high_edge.phrase.phrase, position: 20.0},
      %{phrase: far.phrase.phrase, position: 20.6}
    ]

    assert Phrases.store_current_positions(run, rows) == {:ok, %{matched: 4, quick_wins: 2}}
    assert Phrases.quick_win_range() == 8..20
  end

  test "a Current Position from 8 to 20 makes a Quick Win, and no position makes none" do
    assert Phrases.quick_win?(Decimal.new("8.0"))
    assert Phrases.quick_win?(Decimal.new("20.0"))
    refute Phrases.quick_win?(Decimal.new("7.9"))
    refute Phrases.quick_win?(Decimal.new("20.1"))
    refute Phrases.quick_win?(nil)
  end

  test "a phrase listed twice keeps its best position" do
    run = insert(:run)
    run_phrase = insert(:run_phrase, run: run)
    text = run_phrase.phrase.phrase

    assert {:ok, %{matched: 1}} =
             Phrases.store_current_positions(run, [
               %{phrase: text, position: 14.0},
               %{phrase: String.upcase(text), position: 6.0}
             ])

    assert Decimal.equal?(Repo.get!(RunPhrase, run_phrase.id).current_position, Decimal.new("6.0"))
  end

  test "a phrase listed twice keeps the address of its best position" do
    run = insert(:run)
    run_phrase = insert(:run_phrase, run: run)
    text = run_phrase.phrase.phrase

    assert {:ok, %{matched: 1}} =
             Phrases.store_current_positions(run, [
               %{phrase: text, position: 4, url: "https://strona-testowa.example/lepsza"},
               %{phrase: text, position: 9, url: "https://strona-testowa.example/gorsza"}
             ])

    assert Repo.get!(RunPhrase, run_phrase.id).current_position_url == "https://strona-testowa.example/lepsza"
  end

  test "storing current positions clears a stale address" do
    run = insert(:run)

    stale =
      insert(:run_phrase, run: run, current_position: Decimal.new("12.0"), current_position_url: "https://a.example/")

    assert {:ok, %{matched: 0}} = Phrases.store_current_positions(run, [])

    assert Repo.get!(RunPhrase, stale.id).current_position_url == nil
  end

  test "storing current positions clears the run's stale positions and leaves other runs alone" do
    run = insert(:run)
    stale = insert(:run_phrase, run: run, current_position: Decimal.new("12.0"))
    other_run_phrase = insert(:run_phrase, phrase: stale.phrase, current_position: Decimal.new("15.0"))

    assert Phrases.store_current_positions(run, []) == {:ok, %{matched: 0, quick_wins: 0}}

    assert Repo.get!(RunPhrase, stale.id).current_position == nil
    assert Decimal.equal?(Repo.get!(RunPhrase, other_run_phrase.id).current_position, Decimal.new("15.0"))
  end

  test "market totals sum a niche's kept phrases' country volume and weight their cpc by volume" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 30, cpc: "1.00"})
    second = phrase_in_niche(run, niche, %{volume: 10, cpc: "3.00"})
    without_cpc = phrase_in_niche(run, niche, %{volume: 20, cpc: nil})
    city_only = phrase_in_niche(run, niche, %{volume: nil, cpc: nil})
    insert(:metrics, phrase: city_only.phrase, location_code: run.location_code + 1, search_volume: 700)

    assert %{place: :country, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 60, cpc: cpc, keyword_ids: keyword_ids} = by_niche[niche.id]

    assert Decimal.equal?(cpc, Decimal.new("1.5"))

    assert Enum.sort(keyword_ids) ==
             Enum.sort([first.keyword_id, second.keyword_id, without_cpc.keyword_id, city_only.keyword_id])
  end

  test "a niche's market cpc is the plain average when none of its phrases has a volume" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 0, cpc: "1.00"})
    phrase_in_niche(run, niche, %{volume: nil, cpc: "2.00"})

    assert %{demand: 0, cpc: cpc} = Phrases.market_totals(run).by_niche[niche.id]
    assert Decimal.equal?(cpc, Decimal.new("1.5"))
  end

  test "a niche's market cpc is nil when none of its phrases has a cpc" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 40, cpc: nil})

    assert %{demand: 40, cpc: nil} = Phrases.market_totals(run).by_niche[niche.id]
  end

  test "market totals leave out rejected phrases, phrases without a niche and other runs" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    kept = phrase_in_niche(run, niche, %{volume: 25, cpc: "1.00"})
    phrase_in_niche(run, niche, %{volume: 900, cpc: "9.00", status: :rejected})
    phrase_in_niche(run, nil, %{volume: 300, cpc: "4.00"})
    other_run = insert(:run)
    phrase_in_niche(other_run, insert(:niche, run: other_run), %{volume: 70, cpc: "2.00"})

    %{by_niche: by_niche} = Phrases.market_totals(run)

    assert Map.keys(by_niche) == [niche.id]
    assert %{demand: 25, cpc: cpc, keyword_ids: [keyword_id]} = by_niche[niche.id]
    assert keyword_id == kept.keyword_id
    assert Decimal.equal?(cpc, Decimal.new("1"))
  end

  test "a run without kept phrases has no niche totals and is judged on the country" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_505)
    niche = insert(:niche, run: run)
    rejected = phrase_in_niche(run, niche, %{volume: 10, cpc: "1.00", status: :rejected})
    insert_metrics(rejected, %{location_code: run.city_location_code, volume: 5, cpc: nil, trend: []})

    assert Phrases.market_totals(run) == %{place: :country, by_niche: %{}}
  end

  test "a niche's demand counts its near-identical phrases once" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    trend = [%{"year" => 2026, "month" => 9, "search_volume" => 70}]
    first = kept_phrase(run, niche)
    second = kept_phrase(run, niche)
    different = kept_phrase(run, niche)
    insert_metrics(first, %{location_code: run.location_code, volume: 70, cpc: "2.00", trend: trend})
    insert_metrics(second, %{location_code: run.location_code, volume: 70, cpc: "2.00", trend: trend})
    insert_metrics(different, %{location_code: run.location_code, volume: 35, cpc: "2.00", trend: trend})

    assert %{place: :country, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 105, keyword_ids: keyword_ids} = by_niche[niche.id]

    assert Enum.sort(keyword_ids) == Enum.sort([first.keyword_id, second.keyword_id, different.keyword_id])
  end

  test "a city run whose kept phrases have city figures is judged on the city" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_501)
    niche = insert(:niche, run: run)
    first = kept_phrase(run, niche)
    second = kept_phrase(run, niche)
    insert_metrics(first, %{location_code: run.location_code, volume: 400, cpc: "1.00", trend: []})
    insert_metrics(second, %{location_code: run.location_code, volume: 300, cpc: "1.00", trend: []})
    insert_metrics(first, %{location_code: run.city_location_code, volume: 30, cpc: "2.00", trend: []})
    insert_metrics(second, %{location_code: run.city_location_code, volume: 10, cpc: "4.00", trend: []})

    assert %{place: :city, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 40, cpc: cpc} = by_niche[niche.id]
    assert Decimal.equal?(cpc, Decimal.new("2.5"))
  end

  test "a city run counts a niche's phrases without city figures as nothing when other kept phrases have them" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_502)
    niche_with_city = insert(:niche, run: run)
    niche_without_city = insert(:niche, run: run)
    in_city = kept_phrase(run, niche_with_city)
    country_only = kept_phrase(run, niche_without_city)
    insert_metrics(in_city, %{location_code: run.city_location_code, volume: 20, cpc: nil, trend: []})
    insert_metrics(country_only, %{location_code: run.location_code, volume: 500, cpc: "1.00", trend: []})

    assert %{place: :city, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 0, cpc: nil} = by_niche[niche_without_city.id]
  end

  test "a city run whose only city-searched kept phrase is in no niche is judged on the city" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_506)
    niche = insert(:niche, run: run)
    grouped = kept_phrase(run, niche)
    ungrouped = kept_phrase(run, nil)
    insert_metrics(grouped, %{location_code: run.location_code, volume: 500, cpc: nil, trend: []})
    insert_metrics(ungrouped, %{location_code: run.city_location_code, volume: 20, cpc: nil, trend: []})

    assert %{place: :city, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 0} = by_niche[niche.id]
  end

  test "a city run whose kept phrases have no city figures is judged on the country" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_503)
    niche = insert(:niche, run: run)
    first = kept_phrase(run, niche)
    second = kept_phrase(run, niche)
    insert_metrics(first, %{location_code: run.location_code, volume: 400, cpc: nil, trend: []})
    insert_metrics(second, %{location_code: run.location_code, volume: 300, cpc: nil, trend: []})
    insert_metrics(first, %{location_code: run.city_location_code, volume: nil, cpc: nil, trend: []})

    assert %{place: :country, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 700} = by_niche[niche.id]
  end

  test "a rejected phrase's city figures don't make a run judged on the city" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_504)
    niche = insert(:niche, run: run)
    kept = kept_phrase(run, niche)
    insert_metrics(kept, %{location_code: run.location_code, volume: 90, cpc: nil, trend: []})
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")
    insert_metrics(rejected, %{location_code: run.city_location_code, volume: 60, cpc: nil, trend: []})

    assert %{place: :country, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 90} = by_niche[niche.id]
  end

  test "the kept overview counts the kept Phrases of the given Niches and names the most typed one with its CPC" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 80, cpc: "0.90"})
    phrase_in_niche(run, niche, %{volume: 20, cpc: "3.00"})
    phrase_in_niche(run, niche, %{volume: nil, cpc: nil})
    phrase_in_niche(run, niche, %{volume: 500, cpc: "5.00", status: :rejected})
    phrase_in_niche(insert(:run), nil, %{volume: 900, cpc: "1.00"})

    assert %{kept: 3, most_typed: %{phrase: phrase, volume: 80, cpc: cpc, currency: "USD"}} =
             Phrases.kept_overview(run, %{place: :country, niche_ids: [niche.id]})

    assert phrase == top.phrase.phrase
    assert Decimal.equal?(cpc, Decimal.new("0.90"))
  end

  test "the kept overview neither counts nor names a Phrase of a Niche it wasn't given" do
    run = insert(:run)
    on_offer = insert(:niche, run: run)
    not_given = insert(:niche, run: run, status: :rejected)
    top = phrase_in_niche(run, on_offer, %{volume: 20, cpc: nil})
    phrase_in_niche(run, not_given, %{volume: 700, cpc: nil})

    assert %{kept: 1, most_typed: %{phrase: phrase, volume: 20}} =
             Phrases.kept_overview(run, %{place: :country, niche_ids: [on_offer.id]})

    assert phrase == top.phrase.phrase
  end

  test "the kept overview neither counts nor names a Phrase in no Niche" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 20, cpc: nil})
    phrase_in_niche(run, nil, %{volume: 700, cpc: nil})

    assert %{kept: 1, most_typed: %{phrase: phrase}} =
             Phrases.kept_overview(run, %{place: :country, niche_ids: [niche.id]})

    assert phrase == top.phrase.phrase
  end

  test "the kept overview of a city run names the Phrase most typed in the city with its city CPC and currency" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_507)
    niche = insert(:niche, run: run)
    country_top = kept_phrase(run, niche)
    city_top = kept_phrase(run, niche)
    insert_metrics(country_top, %{location_code: run.location_code, volume: 400, cpc: "1.00", trend: []})
    insert_metrics(country_top, %{location_code: run.city_location_code, volume: 10, cpc: "1.00", trend: []})
    insert(:metrics, phrase: city_top.phrase, location_code: run.location_code, search_volume: 300, currency: "USD")

    insert(:metrics,
      phrase: city_top.phrase,
      location_code: run.city_location_code,
      search_volume: 30,
      cpc: Decimal.new("2.40"),
      currency: "PLN"
    )

    assert %{kept: 2, most_typed: %{phrase: phrase, volume: 30, cpc: cpc, currency: "PLN"}} =
             Phrases.kept_overview(run, %{place: :city, niche_ids: [niche.id]})

    assert phrase == city_top.phrase.phrase
    assert Decimal.equal?(cpc, Decimal.new("2.40"))
  end

  test "the kept overview names no Phrase when no kept Phrase has a Volume" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: nil, cpc: "0.50"})
    phrase_in_niche(run, niche, %{volume: 70, cpc: nil, status: :rejected})

    assert Phrases.kept_overview(run, %{place: :country, niche_ids: [niche.id]}) == %{kept: 1, most_typed: nil}
  end

  test "the kept overview names no Phrase when its kept Phrases are searched 0 times" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 0, cpc: "0.50"})
    phrase_in_niche(run, niche, %{volume: 0, cpc: nil})

    assert Phrases.kept_overview(run, %{place: :country, niche_ids: [niche.id]}) == %{kept: 2, most_typed: nil}
  end

  test "the kept overview of no Niches counts nothing" do
    run = insert(:run)
    phrase_in_niche(run, insert(:niche, run: run, status: :rejected), %{volume: 50, cpc: nil})

    assert Phrases.kept_overview(run, %{place: :country, niche_ids: []}) == %{kept: 0, most_typed: nil}
  end

  test "a city run is judged on the city when a kept Phrase has a city Volume" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_509)
    in_no_niche = kept_phrase(run, nil)
    insert_metrics(in_no_niche, %{location_code: run.city_location_code, volume: 4, cpc: nil, trend: []})

    assert Phrases.judged_place(run) == :city
  end

  test "a city run is judged on the country when only Rejected Phrases or no Phrase have a city Volume" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_510)
    kept = kept_phrase(run, insert(:niche, run: run))
    insert_metrics(kept, %{location_code: run.city_location_code, volume: nil, cpc: nil, trend: []})
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")
    insert_metrics(rejected, %{location_code: run.city_location_code, volume: 60, cpc: nil, trend: []})

    assert Phrases.judged_place(run) == :country
  end

  test "a city run whose kept Phrases are all counted at 0 in the city is judged on the country" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_511)
    niche = insert(:niche, run: run)
    kept = kept_phrase(run, niche)
    insert_metrics(kept, %{location_code: run.location_code, volume: 2_900, cpc: nil, trend: []})
    insert_metrics(kept, %{location_code: run.city_location_code, volume: 0, cpc: nil, trend: []})

    assert Phrases.judged_place(run) == :country
    assert %{place: :country, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 2_900} = by_niche[niche.id]
  end

  test "a run without a city is judged on the country" do
    run = insert(:run)
    phrase_in_niche(run, insert(:niche, run: run), %{volume: 50, cpc: nil})

    assert Phrases.judged_place(run) == :country
  end

  test "a Niche's trend sums its kept Phrases' months in the country, near-identical ones once" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    trend = [trend_month(2026, 10, 40), trend_month(2026, 9, 30)]
    first = kept_phrase(run, niche)
    near_identical = kept_phrase(run, niche)
    different = kept_phrase(run, niche)
    insert_metrics(first, %{location_code: run.location_code, volume: 40, cpc: "1.00", trend: trend})
    insert_metrics(near_identical, %{location_code: run.location_code, volume: 40, cpc: "1.00", trend: trend})

    insert_metrics(different, %{
      location_code: run.location_code,
      volume: 5,
      cpc: nil,
      trend: [trend_month(2026, 10, 5), trend_month(2026, 9, 2)]
    })

    rejected = phrase_in_niche(run, niche, %{volume: nil, cpc: nil, status: :rejected})
    insert_metrics(rejected, %{location_code: run.location_code, volume: 1, cpc: nil, trend: trend})
    other_niche = kept_phrase(run, insert(:niche, run: run))
    insert_metrics(other_niche, %{location_code: run.location_code, volume: 9, cpc: nil, trend: trend})

    assert Phrases.trend_for_niche(run, niche.id, :country) == [
             %{year: 2026, month: 9, volume: 32},
             %{year: 2026, month: 10, volume: 45}
           ]
  end

  test "a city run's Niche trend comes from the city's months" do
    run = insert(:run, city: "Testowo", city_location_code: 1_000_508)
    niche = insert(:niche, run: run)
    phrase = kept_phrase(run, niche)
    country_trend = [trend_month(2026, 10, 400)]
    city_trend = [trend_month(2026, 10, 12)]
    insert_metrics(phrase, %{location_code: run.location_code, volume: 400, cpc: nil, trend: country_trend})
    insert_metrics(phrase, %{location_code: run.city_location_code, volume: 12, cpc: nil, trend: city_trend})

    assert Phrases.trend_for_niche(run, niche.id, :city) == [%{year: 2026, month: 10, volume: 12}]
  end

  test "a Niche whose Phrases have no monthly figures has no trend" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 40, cpc: nil})
    kept_phrase(run, niche)

    assert Phrases.trend_for_niche(run, niche.id, :country) == []
  end

  test "the kept Phrases of a run can be listed on their own, at most a given number" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    phrase_in_niche(run, niche, %{volume: 900, cpc: nil, status: :rejected})

    assert [%RunPhrase{id: top_id, status: :kept}] = Phrases.list_for_run(run, %{status: :kept, limit: 1})
    assert top_id == top.id
  end

  test "the Rejected Phrases of a run can be listed with their reasons" do
    run = insert(:run)
    rejected = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą testową")
    insert(:run_phrase, run: run)

    assert [%RunPhrase{id: rejected_id, rejection_reason: "poza ofertą testową"}] =
             Phrases.list_for_run(run, %{status: :rejected})

    assert rejected_id == rejected.id
  end

  test "a Niche's kept Phrases can be listed without other Niches' Phrases" do
    run = insert(:run)
    niche = insert(:niche, run: run)
    kept = phrase_in_niche(run, niche, %{volume: 40, cpc: nil})
    phrase_in_niche(run, insert(:niche, run: run), %{volume: 80, cpc: nil})

    assert [%RunPhrase{id: kept_id}] = Phrases.list_for_run(run, %{niche_id: niche.id})
    assert kept_id == kept.id
  end

  test "a run's Phrases are counted as kept and as read and left out, without the ones never read or sent as another form" do
    run = insert(:run)
    insert_list(2, :run_phrase, run: run)
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "poza ofertą")

    for reason <- [Rejection.beyond_limit(), Rejection.spelling_variant("kawa"), Rejection.close_variant("kawa")] do
      insert(:run_phrase, run: run, status: :rejected, rejection_reason: reason)
    end

    insert(:run_phrase)

    assert Phrases.count_kept_and_left_out(run) == %{kept: 2, left_out: 1}
    assert Phrases.count_kept_and_left_out(insert(:run)) == %{kept: 0, left_out: 0}
  end

  test "an earlier run's reason for a first page that couldn't be read is listed in today's words" do
    run = insert(:run)

    earlier =
      insert(:run_phrase,
        run: run,
        status: :rejected,
        rejection_reason: "Google's first page couldn't be read for this search"
      )

    today =
      insert(:run_phrase,
        run: run,
        status: :rejected,
        rejection_reason: Dirmoon.Competition.Check.unreadable_first_page_reason()
      )

    assert [%{reason: "I couldn't read the first 10 results Google shows for this search", run_phrases: run_phrases}] =
             Phrases.left_out_by_reason(run)

    assert run_phrases |> Enum.map(& &1.id) |> Enum.sort() == Enum.sort([earlier.id, today.id])
  end

  test "the Phrases left out are grouped by reason, the largest group first, Google's counting reasons as one" do
    run = insert(:run)

    named =
      Enum.map(1..3, fn _number ->
        insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
      end)

    other = insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Another country.")

    symbol =
      insert(:run_phrase,
        run: run,
        status: :rejected,
        rejection_reason: "Google can't count searches with a symbol like ™"
      )

    long =
      insert(:run_phrase,
        run: run,
        status: :rejected,
        rejection_reason: "Google can't count searches longer than 10 words"
      )

    refused = insert(:run_phrase, run: run, status: :rejected, rejection_reason: Countable.refused_reason())
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: Rejection.beyond_limit())

    assert [
             %{reason: "Google can't count these searches", run_phrases: counted},
             %{reason: "Looks for a named roastery.", run_phrases: roasteries},
             %{reason: "Another country.", run_phrases: [%RunPhrase{id: other_id}]}
           ] = Phrases.left_out_by_reason(run)

    assert counted |> Enum.map(& &1.id) |> Enum.sort() == Enum.sort([symbol.id, long.id, refused.id])
    assert roasteries |> Enum.map(& &1.id) |> Enum.sort() == named |> Enum.map(& &1.id) |> Enum.sort()
    assert other_id == other.id
  end

  test "a whole-world run is judged worldwide on its worldwide Metrics, never on a country's" do
    run = insert(:whole_world_run)
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 300, cpc: "2.00"})
    phrase_in_niche(run, niche, %{volume: 100, cpc: "1.00"})
    insert_metrics(first, %{location_code: run.first_page_location_code, volume: 9, cpc: "9.00", trend: []})

    assert Phrases.judged_place(run) == :world
    assert %{place: :world, by_niche: by_niche} = Phrases.market_totals(run)
    assert %{demand: 400, cpc: cpc} = by_niche[niche.id]
    assert Decimal.equal?(cpc, Decimal.new("1.75"))
  end

  test "a whole-world run's lists and overview read its worldwide Metrics" do
    run = insert(:whole_world_run)
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 500, cpc: "1.20"})
    other = phrase_in_niche(run, niche, %{volume: 50, cpc: nil})
    insert_metrics(other, %{location_code: run.first_page_location_code, volume: 9_000, cpc: nil, trend: []})

    assert [%RunPhrase{metrics: %Metrics{search_volume: 500}}, %RunPhrase{metrics: %Metrics{search_volume: 50}}] =
             Phrases.list_for_run(run)

    assert Enum.map(Phrases.top_kept_in_niches(run, 2), & &1.id) == [top.keyword_id, other.keyword_id]
    assert Phrases.top_kept_by_niche(run, 1) == %{niche.id => [top.phrase.phrase]}

    assert %{kept: 2, most_typed: %{phrase: phrase, volume: 500}} =
             Phrases.kept_overview(run, %{place: :world, niche_ids: [niche.id]})

    assert phrase == top.phrase.phrase
  end

  test "a whole-world run's Niche trend comes from the worldwide months" do
    run = insert(:whole_world_run)
    niche = insert(:niche, run: run)
    phrase = kept_phrase(run, niche)

    insert_metrics(phrase, %{
      location_code: Run.market_location_code(run),
      volume: 800,
      cpc: nil,
      trend: [trend_month(2026, 10, 800)]
    })

    insert_metrics(phrase, %{
      location_code: run.first_page_location_code,
      volume: 8,
      cpc: nil,
      trend: [trend_month(2026, 10, 8)]
    })

    assert Phrases.trend_for_niche(run, niche.id, :world) == [%{year: 2026, month: 10, volume: 800}]
  end

  defp row(phrase, search_volume) do
    %{
      phrase: phrase,
      search_volume: search_volume,
      cpc: Decimal.new("0.40"),
      currency: "USD",
      trend: [],
      fetched_at: DateTime.utc_now(:second)
    }
  end

  defp stored_volumes_by_text(location_code) do
    Metrics
    |> from(as: :metrics)
    |> join(:inner, [metrics: metrics], phrase in assoc(metrics, :phrase), as: :phrase)
    |> where([metrics: metrics], metrics.location_code == ^location_code)
    |> select([metrics: metrics, phrase: phrase], {phrase.phrase, metrics.search_volume})
    |> Repo.all()
    |> Map.new()
  end

  defp phrase_in_niche(run, niche, metrics) do
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza niszy"))

    if metrics.volume || metrics.cpc do
      insert(:metrics,
        phrase: phrase,
        location_code: Run.market_location_code(run),
        search_volume: metrics.volume,
        cpc: metrics.cpc && Decimal.new(metrics.cpc)
      )
    end

    insert(:run_phrase, run: run, phrase: phrase, niche: niche, status: Map.get(metrics, :status, :kept))
  end

  defp kept_phrase(run, niche) do
    insert(:run_phrase, run: run, niche: niche, phrase: build(:phrase, phrase: unique_phrase_text("fraza popytu")))
  end

  defp insert_metrics(run_phrase, %{location_code: location_code, volume: volume, cpc: cpc, trend: trend}) do
    insert(:metrics,
      phrase: run_phrase.phrase,
      location_code: location_code,
      search_volume: volume,
      cpc: cpc && Decimal.new(cpc),
      trend: trend
    )
  end

  defp trend_month(year, month, search_volume), do: %{"year" => year, "month" => month, "search_volume" => search_volume}

  defp days_ago(days), do: DateTime.shift(DateTime.utc_now(:second), day: -days)
end
