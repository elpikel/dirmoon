defmodule DirmoonWeb.NicheAdviceTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Research.Run
  alias DirmoonWeb.NicheAdvice

  test "a Go Niche has a good chance, in the accent" do
    assert %{kind: :go, label: "Good chance", class: "text-app-good"} =
             NicheAdvice.advice(summary(%{recommendation: :go, competition: weak()}))
  end

  test "the Start Here Niche, when Go, has the best chance" do
    assert %{kind: :go, label: "Best chance", class: "text-app-good"} =
             NicheAdvice.advice(summary(%{recommendation: :go, competition: weak()}), %{start_here?: true})
  end

  test "a Go Start Here Niche is the best chance, said plainly, and its heading repeats its label" do
    assert NicheAdvice.start_here_heading(summary(%{recommendation: :go, competition: weak()})) == %{
             heading: "Your best chance",
             intro:
               "Of everything people search for about your idea, this is where you're most likely to get customers from Google.",
             repeats_label?: true
           }
  end

  test "a Harder Start Here Niche is the best chance, though not an easy one, and its heading leaves its label to the card" do
    assert NicheAdvice.start_here_heading(summary(%{recommendation: :harder, competition: competition(:strong)})) == %{
             heading: "Your best chance, though not an easy one",
             intro:
               "None of these is easy to get onto Google's first page. This is the one where you have the most room on Google.",
             repeats_label?: false
           }
  end

  test "a Harder Niche against medium competition is possible, but not at once" do
    assert %{kind: :harder, label: "Possible, but not at once", class: "text-on-app-2"} =
             NicheAdvice.advice(summary(%{recommendation: :harder, competition: competition(:medium)}))
  end

  test "a Harder Niche against strong competition is hard to get into, in the warning colour" do
    assert %{kind: :harder, label: "Hard to get in", class: "text-app-warn"} =
             NicheAdvice.advice(summary(%{recommendation: :harder, competition: competition(:strong)}))
  end

  test "a Harder Niche whose first page wasn't checked says so" do
    assert %{kind: :harder, label: "First page not checked", class: "text-on-app-2"} =
             NicheAdvice.advice(summary(%{recommendation: :harder, competition: nil, first_page: nil}))
  end

  test "a Skip Niche is not worth the time, whatever its competition" do
    assert %{kind: :skip, label: "Don't spend time on this", class: "text-on-app-muted"} =
             NicheAdvice.advice(summary(%{recommendation: :skip, competition: weak()}), %{start_here?: true})
  end

  test "the advice says nothing of a rating" do
    advice = NicheAdvice.advice(summary(%{recommendation: :go, competition: weak()}))

    refute advice |> Map.values() |> Enum.any?(&(is_binary(&1) and &1 =~ "out of 10"))
  end

  test "the demand reason gives the monthly searches, or says nobody searches" do
    assert NicheAdvice.advice(summary(%{demand: 1_090})).demand ==
             "People type these searches into Google about 1,090 times a month."

    assert NicheAdvice.advice(summary(%{demand: 1})).demand ==
             "People type these searches into Google about 1 time a month."

    assert NicheAdvice.advice(summary(%{demand: 0})).demand ==
             "Google's figures show nobody typing these: fewer searches than it can measure in a month."
  end

  test "the competition reason counts who holds the first pages checked, with what a weak one means" do
    advice =
      NicheAdvice.advice(
        summary(%{
          recommendation: :go,
          competition: weak(),
          first_page: %{direct: 2, weak: 7, other: 1, total: 10}
        })
      )

    assert advice.competition ==
             "Of the 10 results I checked on Google's first pages for these searches, 7 are guides, blogs, forums or business directories " <>
               "and 2 are businesses like yours. A good page can get onto it."
  end

  test "the competition reason says what medium and strong competition mean" do
    medium =
      NicheAdvice.advice(
        summary(%{
          recommendation: :harder,
          competition: competition(:medium),
          first_page: %{direct: 3, weak: 4, other: 3, total: 10}
        })
      )

    strong =
      NicheAdvice.advice(
        summary(%{
          recommendation: :harder,
          competition: competition(:strong),
          first_page: %{direct: 8, weak: 0, other: 12, total: 20}
        })
      )

    assert medium.competition =~
             ~r/4 are guides.* and 3 are businesses like yours\. Getting onto it is possible, but not at once\.$/

    assert strong.competition =~
             ~r/^Of the 20 results I checked on Google's first pages for these searches, 0 are .* 8 are businesses like yours\. Getting onto it will be hard and slow\.$/
  end

  test "the competition reason takes the singular for one result" do
    advice =
      NicheAdvice.advice(
        summary(%{
          recommendation: :go,
          competition: weak(),
          first_page: %{direct: 0, weak: 1, other: 0, total: 1}
        })
      )

    assert advice.competition =~
             "Of the 1 result I checked on Google's first pages for these searches, " <>
               "1 is a guide, blog, forum or business directory and 0 are businesses like yours."
  end

  test "the competition reason says so when no Phrase was checked" do
    assert NicheAdvice.advice(summary(%{competition: nil, first_page: nil})).competition ==
             "I haven't checked who is on Google's first page for these searches."
  end

  test "a Go verdict says how many search in the country and that weak pages hold most of the first page" do
    verdict =
      NicheAdvice.verdict(
        summary(%{
          recommendation: :go,
          demand: 240,
          competition: weak(),
          first_page: %{direct: 1, weak: 8, other: 1, total: 10}
        }),
        country_run()
      )

    assert verdict ==
             "People in Poland search for this about 240 times a month, and most of Google's first page is " <>
               "guides, blogs, forums and business directories, not businesses like yours. A good page can get onto it."
  end

  test "a Go verdict says when Google's first page shows no results" do
    verdict =
      NicheAdvice.verdict(
        summary(%{
          recommendation: :go,
          demand: 1,
          competition: weak(),
          first_page: %{direct: 0, weak: 0, other: 0, total: 0}
        }),
        country_run()
      )

    assert verdict ==
             "People in Poland search for this about 1 time a month, and Google's first page shows no results " <>
               "for these searches. A good page can get onto it."
  end

  test "a Harder verdict against medium competition counts the businesses like yours, worldwide" do
    verdict =
      NicheAdvice.verdict(
        summary(%{
          recommendation: :harder,
          place: :world,
          demand: 1_500,
          competition: competition(:medium),
          first_page: %{direct: 3, weak: 4, other: 3, total: 10}
        }),
        %Run{}
      )

    assert verdict ==
             "People worldwide search for this about 1,500 times a month, but 3 of the 10 results on Google's first page " <>
               "are businesses like yours. Getting onto it is possible, but not at once."
  end

  test "a Harder verdict against medium competition with no business like yours names who holds the first page" do
    verdict =
      NicheAdvice.verdict(
        summary(%{
          recommendation: :harder,
          demand: 300,
          competition: competition(:medium),
          first_page: %{direct: 0, weak: 4, other: 6, total: 10}
        }),
        country_run()
      )

    assert verdict ==
             "People in Poland search for this about 300 times a month, but big portals hold 6 of the 10 results " <>
               "on Google's first page. Getting onto it is possible, but not at once."
  end

  test "a Harder verdict against strong competition says it will be hard and slow, in the city, singular for one" do
    verdict =
      NicheAdvice.verdict(
        summary(%{
          recommendation: :harder,
          place: :city,
          demand: 1,
          competition: competition(:strong),
          first_page: %{direct: 1, weak: 0, other: 0, total: 1}
        }),
        %Run{city: "Toruń"}
      )

    assert verdict ==
             "People in Toruń search for this about 1 time a month, but 1 of the 1 result on Google's first page " <>
               "is a business like yours. Getting onto it will be hard and slow."
  end

  test "a Harder verdict whose first page wasn't checked says so" do
    verdict = NicheAdvice.verdict(summary(%{recommendation: :harder, demand: 120}), country_run())

    assert verdict ==
             "People in Poland search for this about 120 times a month, but I haven't checked who is on Google's first page, " <>
               "so I can't tell how hard it is to get onto it."
  end

  test "a Skip verdict says how few search and that I'd skip it" do
    verdict = NicheAdvice.verdict(summary(%{recommendation: :skip, demand: 40, competition: weak()}), country_run())

    assert verdict ==
             "People in Poland search for this about 40 times a month. " <>
               "A page about it would bring almost no visitors, so I'd skip it."
  end

  test "a Skip verdict for no searches says almost nobody searches, in a country that takes an article" do
    verdict = NicheAdvice.verdict(summary(%{recommendation: :skip, demand: 0}), %Run{country_name: "United States"})

    assert verdict ==
             "Google's figures show no searches for this in the United States: fewer than it can measure in a month. " <>
               "A page about it would bring almost no visitors, so I'd skip it."
  end

  test "the season is the run of busy months when the year clearly has one" do
    assert NicheAdvice.season(year([10, 10, 50, 90, 80, 70, 60, 50, 10, 10, 10, 10])) == "March to August"
  end

  test "a season of one month is that month's name" do
    assert NicheAdvice.season(year([10, 10, 10, 10, 10, 10, 90, 10, 10, 10, 10, 10])) == "July"
  end

  test "a season may run across the turn of the year" do
    assert NicheAdvice.season(year([90, 80, 10, 10, 10, 10, 10, 10, 10, 10, 10, 70])) == "December to February"
  end

  test "only the last twelve months count for the season" do
    months = trend([{2024, 12, 900}]) ++ year([10, 10, 10, 10, 10, 10, 90, 10, 10, 10, 10, 10])

    assert NicheAdvice.season(months) == "July"
  end

  test "a year without a clear season has none" do
    assert NicheAdvice.season(year(List.duplicate(50, 12))) == nil
    assert NicheAdvice.season(year([60, 50, 50, 50, 50, 50, 100, 50, 50, 50, 50, 50])) == nil
    assert NicheAdvice.season(year([20, 20, 30, 39, 39, 39, 39, 39, 39, 39, 39, 39])) == nil
    assert NicheAdvice.season(year([10, 90, 10, 10, 10, 10, 90, 10, 10, 10, 10, 10])) == nil
    assert NicheAdvice.season(year([10, 90, 90, 90, 90, 90, 90, 90, 90, 90, 10, 10])) == nil
    assert NicheAdvice.season(year(List.duplicate(0, 12))) == nil
  end

  test "fewer than twelve months have no season" do
    assert NicheAdvice.season(year([10, 90, 10, 10, 10, 10, 10, 10, 10, 10, 10])) == nil
    assert NicheAdvice.season([]) == nil
  end

  defp weak, do: competition(:weak)

  defp competition(verdict), do: %{verdict: verdict, holders: "guides and blogs"}

  defp year(volumes),
    do: volumes |> Enum.with_index(1) |> Enum.map(fn {volume, month} -> {2025, month, volume} end) |> trend()

  defp country_run, do: %Run{country_name: "Poland"}

  defp trend(months), do: Enum.map(months, fn {year, month, volume} -> %{year: year, month: month, volume: volume} end)

  defp summary(attrs) do
    Map.merge(
      %{
        demand: 100,
        cpc: Decimal.new("1.00"),
        competition: nil,
        first_page: nil,
        place: :country,
        recommendation: :harder
      },
      attrs
    )
  end
end
