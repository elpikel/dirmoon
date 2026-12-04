defmodule Dirmoon.CompetitionTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.Competition
  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Competition.SerpSnapshot

  test "a big site is one from the configured list, under www or any other subdomain" do
    assert Competition.big_site?("yelp.com")
    assert Competition.big_site?("WWW.Yelp.com")
    assert Competition.big_site?("m.reddit.com")
    assert Competition.big_site?("x.com")
    refute Competition.big_site?("box.com")
    refute Competition.big_site?("notyelp.com")
    refute Competition.big_site?("yelp.com.katalog-testowy.example")
    refute Competition.big_site?(nil)
  end

  test "a big site listed with any ending is that name under a country ending of one or two short parts" do
    assert Competition.big_site?("amazon.com")
    assert Competition.big_site?("www.amazon.co.uk")
    assert Competition.big_site?("amazon.de")
    refute Competition.big_site?("amazon.example.com.pl")
    refute Competition.big_site?("amazon.katalog")
    refute Competition.big_site?("amazon")
    refute Competition.big_site?("shop-amazon.de")
  end

  test "every configured big site is recognised as written" do
    for site <- :dirmoon |> Application.fetch_env!(Competition) |> Keyword.fetch!(:big_sites) do
      assert {site, Competition.big_site?(String.replace_suffix(site, ".*", ".com"))} == {site, true}
    end
  end

  test "the businesses on Google's map are read from the stored answer in Google's order, paid places left out" do
    snapshot = %SerpSnapshot{
      raw:
        raw_with_items([
          organic_item(),
          map_item("Serwis Testowy A", 4.4, 730),
          paid_map_item(),
          map_item("Serwis Testowy B", nil, nil),
          %{"type" => "local_pack", "title" => nil}
        ])
    }

    assert Competition.map_businesses(snapshot) == [
             %{name: "Serwis Testowy A", rating: 4.4, reviews: 730},
             %{name: "Serwis Testowy B", rating: nil, reviews: nil}
           ]
  end

  test "a stored answer without a map, or without items at all, has no businesses on a map" do
    assert Competition.map_businesses(%SerpSnapshot{raw: raw_with_items([organic_item()])}) == []
    assert Competition.map_businesses(%SerpSnapshot{raw: %{}}) == []
    assert Competition.map_businesses(%SerpSnapshot{raw: %{"tasks" => [%{"result" => [%{"items" => nil}]}]}}) == []
  end

  test "a run's map counts say for how many of its checked Phrases Google shows a map" do
    run = insert(:run)
    other_run = insert(:run)

    for items <- [
          [map_item("Serwis Testowy A", 4.4, 730)],
          [organic_item()],
          [organic_item(), map_item("Serwis Testowy B", 5, 2)]
        ] do
      phrase = insert(:phrase)
      snapshot = insert(:serp_snapshot, phrase: phrase, raw: raw_with_items(items))
      insert(:serp_assessment, run: run, phrase: phrase, serp_snapshot: snapshot)
    end

    other_phrase = insert(:phrase)
    insert(:serp_assessment, run: other_run, phrase: other_phrase)

    assert Competition.map_counts_for_run(run) == %{checked: 3, with_map: 2}
    assert Competition.map_counts_for_run(other_run) == %{checked: 1, with_map: 0}
    assert Competition.map_counts_for_run(insert(:run)) == %{checked: 0, with_map: 0}
  end

  test "competition is weak when blogs, forums and directories hold most of the top 10" do
    labels = labels(blog: 3, forum: 2, directory: 1, direct_competitor: 4)

    assert Competition.verdict(labels) == :weak
  end

  test "competition is strong when direct competitors hold most of the top 10" do
    labels = labels(direct_competitor: 6, blog: 4)

    assert Competition.verdict(labels) == :strong
  end

  test "competition is strong when direct competitors hold five of the top 10" do
    labels = labels(direct_competitor: 5, blog: 3, portal: 2)

    assert Competition.verdict(labels) == :strong
  end

  test "competition is medium when neither weak page types nor direct competitors hold most of the top 10" do
    labels = labels(portal: 4, direct_competitor: 3, blog: 3)

    assert Competition.verdict(labels) == :medium
  end

  test "half of the top 10 held by weak page types is not a majority" do
    labels = labels(blog: 5, portal: 5)

    assert Competition.verdict(labels) == :medium
  end

  test "an empty top 10 is weak competition" do
    assert Competition.verdict([]) == :weak
  end

  test "who holds the top 10 names the two most common page types, the higher ranked first on a tie" do
    labels = labels(portal: 2, forum: 3, blog: 3, direct_competitor: 2)

    assert Competition.holders(labels) == "forums, guides and blogs"
  end

  test "who holds the top 10 names one page type when only one holds it" do
    assert Competition.holders(labels(direct_competitor: 10)) == "businesses like yours"
  end

  test "who holds an empty top 10 says there are no results" do
    assert Competition.holders([]) == "no results"
  end

  test "the first page lists the snapshot's results in position order with the name of each one's page type" do
    results = [
      %{"position" => 2, "url" => "https://drugi.example/", "domain" => "drugi.example", "title" => "Drugi"},
      %{"position" => 1, "url" => "https://pierwszy.example/", "domain" => "pierwszy.example", "title" => "Pierwszy"},
      %{"position" => 3, "url" => "https://trzeci.example/", "domain" => "trzeci.example", "title" => nil}
    ]

    assessment =
      build(:serp_assessment,
        serp_snapshot: build(:serp_snapshot, results: results),
        labels: [%{"position" => 1, "page_type" => "directory"}, %{"position" => 2, "page_type" => "forum"}]
      )

    assert Competition.first_page(assessment) == [
             %{
               position: 1,
               domain: "pierwszy.example",
               url: "https://pierwszy.example/",
               title: "Pierwszy",
               page_type: :directory,
               page_type_name: "business directory"
             },
             %{
               position: 2,
               domain: "drugi.example",
               url: "https://drugi.example/",
               title: "Drugi",
               page_type: :forum,
               page_type_name: "forum"
             },
             %{
               position: 3,
               domain: "trzeci.example",
               url: "https://trzeci.example/",
               title: nil,
               page_type: nil,
               page_type_name: nil
             }
           ]
  end

  test "every page type has a Polish name for one result" do
    assert SerpAssessment.page_type_names() |> Map.keys() |> Enum.sort() == Enum.sort(SerpAssessment.page_types())
  end

  test "every page type has a Polish plural for the holders summary" do
    assert SerpAssessment.page_type_plurals() |> Map.keys() |> Enum.sort() == Enum.sort(SerpAssessment.page_types())
  end

  test "the checked line says how many of the phrases are checked, in Polish" do
    assert Competition.checked_line(4, 10) == "4 of 10 searches checked"
    assert Competition.checked_line(0, 3) == "0 of 3 searches checked"
    assert Competition.checked_line(1, 1) == "1 of 1 search checked"
  end

  test "the weak share is the part of the labelled results held by blogs, forums and directories" do
    assert Competition.weak_share(labels(blog: 2, forum: 1, directory: 1, portal: 4, direct_competitor: 2)) == 0.4
    assert Competition.weak_share([]) == nil
  end

  test "the run's assessments come by phrase with their snapshot results" do
    run = insert(:run)
    phrase = insert(:phrase)
    snapshot = insert(:serp_snapshot, phrase: phrase)
    assessment = insert(:serp_assessment, run: run, phrase: phrase, serp_snapshot: snapshot, verdict: :medium)
    insert(:serp_assessment, run: insert(:run), phrase: phrase, serp_snapshot: snapshot)

    assert %{} = assessments = Competition.assessments_for_run(run)
    assert Map.keys(assessments) == [phrase.id]

    assert %SerpAssessment{id: assessment_id, verdict: :medium, serp_snapshot: %SerpSnapshot{results: results}} =
             Map.fetch!(assessments, phrase.id)

    assert assessment_id == assessment.id
    assert results == snapshot.results
  end

  test "the freshest snapshot younger than the maximum age is the one reused" do
    phrase = insert(:phrase)
    now = DateTime.utc_now(:second)
    insert(:serp_snapshot, phrase: phrase, fetched_at: DateTime.shift(now, day: -10))
    freshest = insert(:serp_snapshot, phrase: phrase, fetched_at: DateTime.shift(now, day: -2))
    insert(:serp_snapshot, phrase: phrase, location_code: 9_990_001, fetched_at: now)

    assert %SerpSnapshot{id: freshest_id} = Competition.fresh_snapshot(phrase.id, 2616)
    assert freshest_id == freshest.id
  end

  test "no snapshot is reused once it is older than the maximum age" do
    phrase = insert(:phrase)
    insert(:serp_snapshot, phrase: phrase, fetched_at: DateTime.shift(DateTime.utc_now(:second), day: -31))

    assert Competition.fresh_snapshot(phrase.id, 2616) == nil
  end

  test "the run's assessment summaries give each assessed Phrase's verdict and labels" do
    run = insert(:run)
    labels = labels(direct_competitor: 6, portal: 4)
    assessment = insert(:serp_assessment, run: run, phrase: insert(:phrase), labels: labels, verdict: :strong)
    insert(:serp_assessment, phrase: insert(:phrase))

    assert Competition.assessment_summaries_for_run(run) == %{
             assessment.keyword_id => %{verdict: :strong, labels: labels}
           }
  end

  test "direct competitors in a top 10 are counted" do
    assert Competition.direct_competitor_count(labels(direct_competitor: 3, blog: 7)) == 3
    assert Competition.direct_competitor_count([]) == 0
  end

  test "every Page Type has a plural for who holds the top 10" do
    for page_type <- SerpAssessment.page_types() do
      assert Map.has_key?(SerpAssessment.page_type_plurals(), page_type)
    end
  end

  defp labels(counts_by_page_type) do
    counts_by_page_type
    |> Enum.flat_map(fn {page_type, count} -> List.duplicate(Atom.to_string(page_type), count) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {page_type, position} -> %{"position" => position, "page_type" => page_type} end)
  end

  defp raw_with_items(items), do: %{"tasks" => [%{"result" => [%{"items" => items}]}]}

  defp organic_item, do: %{"type" => "organic", "title" => "Wynik testowy", "rank_group" => 1}

  defp map_item(name, rating, reviews) do
    %{
      "type" => "local_pack",
      "title" => name,
      "is_paid" => false,
      "rating" => rating && %{"value" => rating, "votes_count" => reviews}
    }
  end

  defp paid_map_item, do: %{"type" => "local_pack", "title" => "Serwis Testowy Płatny", "is_paid" => true}
end
