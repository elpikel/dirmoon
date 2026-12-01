defmodule DirmoonWeb.Results.NicheEvidenceTest do
  use Dirmoon.DataCase, async: true

  import DirmoonWeb.ReportFixtures
  import Phoenix.LiveViewTest

  alias DirmoonWeb.Results.EvidenceRows
  alias DirmoonWeb.Results.NicheEvidence
  alias DirmoonWeb.Results.Report

  @hook "DirmoonWeb.Results.NicheEvidence.ScrollIntoView"

  test "on the results screen the evidence needs the screen: its rows toggle, a button shows all searches and starts a price check" do
    %{run: run, summary: summary, page: page} = niche_page()
    {checked, other} = page.detail |> NicheEvidence.phrase_rows(%{all?: false}) |> Enum.split_with(& &1.checked?)

    html =
      render_component(
        &NicheEvidence.evidence/1,
        evidence_assigns(%{run: run, summary: summary, page: page, rows: {checked, other}})
      )

    document = LazyHTML.from_fragment(html)

    assert document |> LazyHTML.query("#niche-evidence") |> LazyHTML.attribute("phx-hook") == [@hook]
    assert document |> LazyHTML.query("summary[phx-click='toggle_evidence']") |> Enum.count() == 5
    assert document |> LazyHTML.query("#all-phrases[phx-click='show_all_niche_phrases']") |> Enum.count() == 1
    assert document |> LazyHTML.query("#check-prices[phx-click='check_prices']") |> Enum.count() == 1
    assert document |> LazyHTML.query("[data-part='more-sites'][phx-click='open_first_page']") |> Enum.count() == 2
    assert document |> LazyHTML.query("#niche-other-phrases tr") |> Enum.count() == 10
  end

  defp niche_page do
    run = ready_run()
    niche_with_phrases(run, %{name: "Palarnie", volume: 900, count: 14, checked: 2})
    %{start_here: summary} = Report.build(run, [])
    %{run: run, summary: summary, page: Report.detail(run, summary)}
  end

  defp evidence_assigns(%{run: run, summary: summary, page: page, rows: {checked, other}}) do
    %{
      run: run,
      summary: summary,
      detail: page.detail,
      niche_phrases: stream_entries(checked),
      other_niche_phrases: stream_entries(other),
      show_all_niche_phrases: false,
      price_check: page.price_check,
      competitor_page_count: page.competitor_page_count,
      page_comparison: page.page_comparison,
      site_page: summary.site_page,
      rows: EvidenceRows.new()
    }
  end

  defp stream_entries(rows), do: Enum.map(rows, &{"niche-phrases-#{&1.id}", &1})
end
