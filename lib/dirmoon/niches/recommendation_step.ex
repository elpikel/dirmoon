defmodule Dirmoon.Niches.RecommendationStep do
  @moduledoc """
  Step 7: counts the Recommendations of the run's proposed Niches
  (`Dirmoon.Niches.list_summaries/1`): how many to go for, how many harder
  and how many to skip. Nothing is stored on the Niches, so running it again
  gives the same counts.
  """

  alias Dirmoon.Format
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Research.Run

  @no_niches_error "No topics to choose from"
  @niche_forms %{one: "topic", other: "topics"}

  @doc """
  Returns `{:ok, %{result: line, output: %{"niches" => 9, "go" => 2, "harder" => 3, "skip" => 4, "place" => "country", "skip_below" => cut_off}}}`,
  the line counting them in words ("N topics" with the number to go for,
  harder and to skip) and the output with the skip cut-off of the place the
  run is judged on, or
  `{:error, "#{@no_niches_error}"}` when the run has no proposed Niche.
  """
  def recommend(%Run{} = run) do
    case run |> Niches.list_summaries() |> Enum.filter(&proposed?/1) do
      [] -> {:error, @no_niches_error}
      [%{place: place} | _rest] = summaries -> {:ok, counted(summaries, place)}
    end
  end

  defp proposed?(%{niche: %Niche{status: status}}), do: status == :proposed

  defp counted(summaries, place) do
    by_recommendation = Enum.frequencies_by(summaries, & &1.recommendation)

    counts = %{
      niches: length(summaries),
      go: Map.get(by_recommendation, :go, 0),
      harder: Map.get(by_recommendation, :harder, 0),
      skip: Map.get(by_recommendation, :skip, 0)
    }

    %{
      result: result_line(counts),
      output: %{
        "niches" => counts.niches,
        "go" => counts.go,
        "harder" => counts.harder,
        "skip" => counts.skip,
        "place" => Atom.to_string(place),
        "skip_below" => Niches.skip_cut_off(place)
      }
    }
  end

  defp result_line(counts) do
    "#{counts.niches} #{Format.plural(counts.niches, @niche_forms)}: " <>
      "#{counts.go} to go for, #{counts.harder} harder, #{counts.skip} to skip"
  end
end
