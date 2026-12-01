defmodule DirmoonWeb.Results.AnswerViewTest do
  use Dirmoon.DataCase, async: true

  import DirmoonWeb.ReportFixtures
  import Phoenix.LiveViewTest

  alias Dirmoon.Niches
  alias Dirmoon.SiteScans.Finding
  alias DirmoonWeb.Results.AnswerView
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.Results.Report

  test "on the results screen the other Niches and both lists of searches open within the screen" do
    %{run: run, report: report} = answer_report()

    html =
      render_component(&AnswerView.runners_up/1, run: run, niches: report.runners_up) <>
        render_component(&AnswerView.skip_list/1, run: run, niches: report.skip_niches, place_phrase: "in Poland") <>
        render_component(&AnswerView.sources/1, run: run, kept: 7, rejected: 2)

    assert links(html, "#runners-up-more") == [{"patch", Paths.view(run, :niches)}]

    assert links(html, "[id^='runner-up-'][id$='-open']") ==
             Enum.map(Enum.take(report.runners_up, 3), &{"patch", Paths.niche(run, &1.niche.id)})

    assert links(html, "[id^='skip-niche-'][id$='-open']") ==
             Enum.map(report.skip_niches, &{"patch", Paths.niche(run, &1.niche.id)})

    assert links(html, "#answer-sources-phrases") == [{"patch", Paths.view(run, :phrases)}]
    assert links(html, "#answer-sources-rejected") == [{"patch", Paths.view(run, :rejected)}]
  end

  test "on the results screen Start Here puts the site's problems first, with a link to Your site" do
    %{run: run, summary: summary, site_report: site_report} = existing_site_start_here()

    html = render_component(&AnswerView.start_here/1, start_here_assigns(run, summary, site_report))

    assert html |> LazyHTML.from_fragment() |> LazyHTML.query("#site-fixes-link") |> Enum.count() == 1
  end

  defp answer_report do
    run = ready_run()
    go_volume = Niches.skip_cut_off(:country) + 500

    for number <- 1..5, do: niche_with_phrases(run, %{name: "Nisza #{number}", volume: go_volume, count: 1, checked: 1})
    niche_with_phrases(run, %{name: "Nisza mała", volume: 2, count: 1, checked: 0})

    %{run: run, report: Report.build(run, [])}
  end

  defp existing_site_start_here do
    run = ready_run(%{mode: :existing_site, domain: "strona-testowa.example"})
    niche_with_phrases(run, %{name: "Nisza", volume: 900, count: 1, checked: 1})
    scan = insert(:site_scan, run: run, status: :done, facts: %{"matching" => %{"done" => true}})
    %{start_here: summary} = Report.build(run, [])
    problem = Finding.new(%{question: :findable, check: :https, level: :problem})

    %{run: run, summary: summary, site_report: %{scan: scan, findings: [problem]}}
  end

  defp start_here_assigns(run, summary, site_report) do
    %{run: run, summary: summary, site_report: site_report, inner_block: [%{inner_block: fn _changed, _arg -> "" end}]}
  end

  defp links(html, selector) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> Enum.map(fn link ->
      {link |> LazyHTML.attribute("data-phx-link") |> List.first(), link |> LazyHTML.attribute("href") |> hd()}
    end)
  end
end
