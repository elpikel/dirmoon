defmodule DirmoonWeb.Results.PhraseListTest do
  use Dirmoon.DataCase, async: true

  import Phoenix.LiveViewTest

  alias DirmoonWeb.Results.PhraseList

  test "on the results screen the list is a stream the screen fills" do
    document =
      (&PhraseList.list/1)
      |> render_component(id: "phrases", rows: [], shown: 0, total: 0, empty: "No searches yet.")
      |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("#phrases[phx-update='stream']") |> Enum.count() == 1
  end

  test "a list that stops short of all the kept searches says how many it shows" do
    html = render_component(&PhraseList.list/1, id: "phrases", rows: [], shown: 1, total: 4, empty: "None.")

    assert html =~ "Showing the first 1 of 4."
  end
end
