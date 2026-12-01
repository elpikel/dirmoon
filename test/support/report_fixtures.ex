defmodule DirmoonWeb.ReportFixtures do
  @moduledoc """
  Data for the report components' tests: a run whose results are ready, its
  Niches with kept searches.
  """
  import Dirmoon.Factory

  alias Dirmoon.Research.Run

  def ready_run(attrs \\ %{}) do
    insert(:run, Map.merge(%{status: :awaiting_choice, steps: build_run_steps(Map.new(1..7, &{&1, :done}))}, attrs))
  end

  @doc """
  A Niche of `run` with `count` kept searches, the most typed first; the
  first `checked` have a first page whose first two results are businesses
  like yours.
  """
  def niche_with_phrases(%Run{} = run, %{name: name, volume: volume, count: count, checked: checked}) do
    niche = insert(:niche, run: run, name: name, reading: "What people want from #{name}.")

    for position <- 1..count//1 do
      phrase = insert(:phrase, phrase: unique_phrase_text("#{name} fraza"))

      insert(:metrics,
        phrase: phrase,
        location_code: Run.market_location_code(run),
        search_volume: volume - position,
        cpc: Decimal.new("1.20"),
        currency: "USD"
      )

      insert(:run_phrase, run: run, phrase: phrase, niche: niche)
      if position <= checked, do: insert(:serp_assessment, run: run, phrase: phrase, labels: first_page_labels())
    end

    niche
  end

  defp first_page_labels do
    Enum.map(1..10, fn position ->
      %{"position" => position, "page_type" => if(position <= 2, do: "direct_competitor", else: "blog")}
    end)
  end
end
