defmodule DirmoonWeb.Results.NichesViewTest do
  use Dirmoon.DataCase, async: true

  import DirmoonWeb.ReportFixtures
  import Phoenix.LiveViewTest

  alias DirmoonWeb.Results.NichesView
  alias DirmoonWeb.Results.Paths
  alias DirmoonWeb.Results.Report

  test "on the results screen each Niche opens on its own page within the screen" do
    run = ready_run()
    for number <- 1..2, do: niche_with_phrases(run, %{name: "Nisza #{number}", volume: 900, count: 1, checked: 1})
    report = Report.build(run, [])

    html = render_component(&NichesView.niches/1, run: run, niches: report.niches_on_offer, start_here: report.start_here)

    assert open_links(html) == Enum.map(report.niches_on_offer, &{"patch", Paths.niche(run, &1.niche.id)})
  end

  defp open_links(html) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[id^='niche-row-'][id$='-open']")
    |> Enum.map(fn link ->
      {link |> LazyHTML.attribute("data-phx-link") |> List.first(), link |> LazyHTML.attribute("href") |> hd()}
    end)
  end
end
