defmodule DirmoonWeb.Results.PathsTest do
  use Dirmoon.DataCase, async: true

  alias DirmoonWeb.Results.Paths

  test "every view's path opens that view again" do
    run = insert(:run)

    for view <- Paths.views() do
      assert run |> Paths.view(view) |> view_param() |> Paths.view_for_param() == view
    end
  end

  test "a Niche's path opens that Niche under all topics" do
    run = insert(:run)
    niche = insert(:niche, run: run)

    query = run |> Paths.niche(niche.id) |> query()

    assert query == %{"view" => "topics", "niche" => Integer.to_string(niche.id)}
    assert Paths.view_for_param(query["view"]) == :niches
  end

  test "the paths lead to the run's results screen" do
    run = insert(:run)

    assert run |> Paths.view(:niches) |> URI.parse() |> Map.fetch!(:path) == "/app/runs/#{run.id}/results"
  end

  test "the topics view keeps its address" do
    run = insert(:run)

    assert run |> Paths.view(:niches) |> view_param() == "topics"
  end

  test "an unknown, missing or old view opens the answer" do
    assert Paths.view_for_param("niches") == :answer
    assert Paths.view_for_param("unknown") == :answer
    assert Paths.view_for_param(nil) == :answer
  end

  test "a view the results screen doesn't have has no path" do
    run = insert(:run)

    assert_raise KeyError, fn -> Paths.view(run, :unknown) end
  end

  defp view_param(path), do: path |> query() |> Map.fetch!("view")

  defp query(path), do: path |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
end
