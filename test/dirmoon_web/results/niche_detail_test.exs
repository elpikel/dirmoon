defmodule DirmoonWeb.Results.NicheDetailTest do
  use Dirmoon.DataCase, async: true

  import DirmoonWeb.ReportFixtures
  import Phoenix.LiveViewTest

  alias DirmoonWeb.Results.NicheDetail
  alias DirmoonWeb.Results.Paths

  test "on the results screen the breadcrumb leads back within the screen" do
    run = ready_run()
    niche = niche_with_phrases(run, %{name: "Palarnie", volume: 900, count: 1, checked: 1})

    html = render_component(&NicheDetail.opened/1, opened_assigns(niche, Paths.view(run, :niches)))

    assert parent_link(html) == {"patch", Paths.view(run, :niches)}
  end

  defp opened_assigns(niche, parent_path) do
    %{
      niche: niche,
      parent: %{path: parent_path, label: "What people look for"},
      inner_block: [%{inner_block: fn _changed, _arg -> "" end}]
    }
  end

  defp parent_link(html) do
    [link] = html |> LazyHTML.from_fragment() |> LazyHTML.query("#niche-breadcrumb-parent") |> Enum.to_list()
    {link |> LazyHTML.attribute("data-phx-link") |> List.first(), link |> LazyHTML.attribute("href") |> hd()}
  end
end
