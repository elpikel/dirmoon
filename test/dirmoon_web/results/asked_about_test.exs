defmodule DirmoonWeb.Results.AskedAboutTest do
  use Dirmoon.DataCase, async: true

  import Phoenix.LiveViewTest

  alias DirmoonWeb.Results.AskedAbout

  @long_description String.duplicate("A coffee roastery in London selling beans online. ", 5)

  test "on the results screen a long description is clamped, with a button to show all of it" do
    run = insert(:run, description: @long_description)

    document = (&AskedAbout.asked_about/1) |> render_component(run: run, expanded?: false) |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("#run-description") |> LazyHTML.attribute("class") |> hd() =~ "line-clamp-4"
    assert document |> LazyHTML.query("#run-description-toggle[phx-click='toggle_description']") |> Enum.count() == 1
  end
end
