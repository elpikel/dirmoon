defmodule Dirmoon.Workers.RecommendNiches do
  @moduledoc """
  Step 7 of a Research Run: count the Recommendations of the run's Niches
  (`Dirmoon.Niches.RecommendationStep`). After it the run awaits a Niche choice.
  """
  use Oban.Worker, queue: :pipeline, max_attempts: 3

  alias Dirmoon.Niches.RecommendationStep
  alias Dirmoon.Research.StepRunner

  @impl Oban.Worker
  def perform(job), do: StepRunner.run(job, 7, &RecommendationStep.recommend/1)

  @impl Oban.Worker
  def timeout(_job), do: to_timeout(minute: 5)
end
