defmodule DirmoonWeb.Results.LeftOutTest do
  use Dirmoon.DataCase, async: true

  import DirmoonWeb.ReportFixtures
  import Phoenix.LiveViewTest

  alias Dirmoon.Phrases
  alias DirmoonWeb.Results.LeftOut

  test "on the results screen a reason's searches show once its button has opened it" do
    reasons = left_out_reasons()
    [opened, closed] = Enum.map(reasons, & &1.reason)

    document =
      (&LeftOut.list/1)
      |> render_component(reasons: reasons, opened: MapSet.new([opened]))
      |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("button[phx-click='toggle_left_out']") |> LazyHTML.attribute("phx-value-reason") ==
             [opened, closed]

    assert document |> LazyHTML.query("[id^='rejected-phrases-']") |> Enum.count() == 2
  end

  test "with nothing left out it says so" do
    document = (&LeftOut.list/1) |> render_component(reasons: []) |> LazyHTML.from_fragment()

    assert document |> LazyHTML.query("#left-out-empty") |> Enum.count() == 1
  end

  defp left_out_reasons do
    run = ready_run()
    for _number <- 1..2, do: insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a job.")
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
    Phrases.left_out_by_reason(run)
  end
end
