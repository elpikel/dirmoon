defmodule Dirmoon.Research.StatusLine do
  @moduledoc """
  The status sentence of a Research Run: one first-person line saying
  what dirmoon is doing or found, built only from the run's state (its status,
  its Steps and the latest progress), never by the LLM. See
  `docs/design/README.md` section 8.2.

  Every sentence lives in `@sentences`, keyed by run status, or by
  `{:running, step_key}` (a key from `Dirmoon.Research.Steps`) for a running
  run. Templates fill `%{step}`,
  `%{reason}`, `%{checked}` and `%{total}`.
  """

  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.Steps

  @competition_step Steps.number!(:competition)

  @sentences %{
    {:running, :seeds} => "I'm turning the description into starting searches and customer questions.",
    {:running, :expansion} => "I'm looking up what people really type into Google, starting from those ideas.",
    {:running, :volumes} =>
      "I'm checking how many times a month people type each search and what businesses pay Google for one ad click.",
    {:running, :filter_and_group} =>
      "I'm leaving out searches that aren't about the business and sorting the rest into topics.",
    {:running, :competition} =>
      "I'm checking who is on Google's first page for the searches people type most. When I'm done, you'll see the answer and which topic is your best chance.",
    {:running, :current_positions} => "I'm checking which searches the site already shows up for on Google.",
    {:running, :recommendations} => "I'm sorting the topics into ones to go for, harder ones and ones to skip.",
    :competition_progress =>
      "I'm checking who is on Google's first page for the searches people type most (%{checked} of %{total}). " <>
        "When I'm done, you'll see the answer and which topic is your best chance.",
    :running => "I'm working on the research.",
    :awaiting_choice => "The answer is ready. Open the results.",
    :stopped => "I stopped the research at step %{step}. You can resume it.",
    :stopped_after_last_step => "I stopped the research. You can resume it.",
    :failed => "Step %{step} failed: %{reason}.",
    :failed_without_step => "The research failed."
  }

  @doc """
  The status sentence for a run with its Steps loaded, and the latest
  progress message of its running Step (`nil` when there is none).
  """
  def sentence(%{run: %Run{} = run, progress: progress}) do
    step = current_step(run)

    run
    |> sentence_key(step, progress)
    |> fill()
  end

  @doc """
  The shown Step (`Dirmoon.Research.Steps.shown/0`) the run is at: one at
  work or queued, else a failed one, else the first that isn't done or
  skipped; `nil` when there is none. A stored Step 8 is never the current one.
  """
  def current_step(%Run{steps: steps}) when is_list(steps) do
    shown = Enum.filter(steps, &Steps.shown?(&1.number))

    Enum.find(shown, &RunStep.in_progress?/1) ||
      Enum.find(shown, &(&1.status == :failed)) ||
      Enum.find(shown, &(not RunStep.finished?(&1)))
  end

  defp sentence_key(%Run{status: :running}, %RunStep{number: @competition_step}, %{
         step: @competition_step,
         checked: checked,
         total: total
       }) do
    {:competition_progress, %{checked: checked, total: total}}
  end

  defp sentence_key(%Run{status: :running}, %RunStep{number: number}, _progress) do
    %{key: step_key} = Steps.get!(number)
    {{:running, step_key}, %{}}
  end

  defp sentence_key(%Run{status: :running}, nil, _progress), do: {:running, %{}}
  defp sentence_key(%Run{status: :stopped}, %RunStep{number: number}, _progress), do: {:stopped, %{step: number}}
  defp sentence_key(%Run{status: :stopped}, nil, _progress), do: {:stopped_after_last_step, %{}}

  defp sentence_key(%Run{status: :failed}, %RunStep{status: :failed, number: number, error: error}, _progress) do
    {:failed, %{step: number, reason: readable_reason(error)}}
  end

  defp sentence_key(%Run{status: :failed}, _not_failed_step, _progress), do: {:failed_without_step, %{}}
  defp sentence_key(%Run{status: status}, _step, _progress), do: {status, %{}}

  defp fill({key, bindings}) do
    template = Map.fetch!(@sentences, key)

    Enum.reduce(bindings, template, fn {name, value}, sentence ->
      text = to_string(value)
      String.replace(sentence, "%{#{name}}", text)
    end)
  end

  defp readable_reason(nil), do: "unknown error"

  defp readable_reason(error) do
    error
    |> String.trim()
    |> String.trim_trailing(".")
  end
end
