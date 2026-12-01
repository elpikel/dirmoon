defmodule Dirmoon.Research.StatusLine do
  @moduledoc """
  The status sentence of a Research Run: one first-person line saying
  what dirmoon is doing or found, built only from the run's state (its status,
  its Steps and the progress its running Step stored), never by the LLM. See
  `docs/design/README.md` section 8.2. A failed Step is named without its
  stored error: a service's message never reaches a screen
  (`Dirmoon.PlainFailure`).

  Every sentence lives in `@sentences`, keyed by run status, or by
  `{:running, step_key}` (a key from `Dirmoon.Research.Steps`) for a running
  run. Templates fill `%{step}`, `%{checked}` and `%{total}`.
  """

  alias Dirmoon.PlainFailure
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
      "I'm leaving out searches that aren't about the business and putting the rest together by what people look for.",
    {:running, :competition} =>
      "I'm checking who is in the first 10 results Google shows for the searches people type most. When I'm done, you'll see the answer and your best chance.",
    {:running, :current_positions} => "I'm checking which searches the site already shows up for on Google.",
    {:running, :recommendations} =>
      "For everything people look for, I'm checking two things: do enough people search for it, and can you get into the first 10 results Google shows.",
    :competition_progress =>
      "I'm checking who is in the first 10 results Google shows for the searches people type most (%{checked} of %{total}). " <>
        "When I'm done, you'll see the answer and your best chance.",
    :running => "I'm working on the research.",
    :awaiting_choice => "The answer is ready. Open the results.",
    :stopped => "I stopped the research at step %{step}. You can resume it.",
    :stopped_after_last_step => "I stopped the research. You can resume it.",
    :failed => "Step %{step} didn't finish. You can resume it.",
    :failed_for_good => "Step %{step} didn't finish.",
    :failed_without_step => "The research failed."
  }

  @doc "The status sentence for a run with its Steps loaded."
  def sentence(%Run{} = run) do
    step = current_step(run)

    run
    |> sentence_key(step)
    |> fill()
  end

  @doc """
  The shown Step (`Dirmoon.Research.Steps.shown_for/1` of its Mode) the run is at: one at
  work or queued, else a failed one, else the first that isn't done or
  skipped; `nil` when there is none. A stored Step 8 is never the current one.
  """
  def current_step(%Run{steps: steps, mode: run_mode}) when is_list(steps) do
    shown_numbers = run_mode |> Steps.shown_for() |> Enum.map(& &1.number)
    shown = Enum.filter(steps, &(&1.number in shown_numbers))

    Enum.find(shown, &RunStep.in_progress?/1) ||
      Enum.find(shown, &(&1.status == :failed)) ||
      Enum.find(shown, &(not RunStep.finished?(&1)))
  end

  defp sentence_key(%Run{status: :running}, %RunStep{
         number: @competition_step,
         status: :running,
         progress: %{"done" => checked, "total" => total}
       }) do
    {:competition_progress, %{checked: checked, total: total}}
  end

  defp sentence_key(%Run{status: :running}, %RunStep{number: number}) do
    %{key: step_key} = Steps.get!(number)
    {{:running, step_key}, %{}}
  end

  defp sentence_key(%Run{status: :running}, nil), do: {:running, %{}}

  defp sentence_key(%Run{status: :stopped} = run, %RunStep{number: number}),
    do: {:stopped, %{step: Steps.displayed_number(number, run.mode)}}

  defp sentence_key(%Run{status: :stopped}, nil), do: {:stopped_after_last_step, %{}}

  defp sentence_key(%Run{status: :failed} = run, %RunStep{status: :failed, number: number, error: error}) do
    step = Steps.displayed_number(number, run.mode)
    if PlainFailure.resume_helps?(error), do: {:failed, %{step: step}}, else: {:failed_for_good, %{step: step}}
  end

  defp sentence_key(%Run{status: :failed}, _not_failed_step), do: {:failed_without_step, %{}}
  defp sentence_key(%Run{status: status}, _step), do: {status, %{}}

  defp fill({key, bindings}) do
    template = Map.fetch!(@sentences, key)

    Enum.reduce(bindings, template, fn {name, value}, sentence ->
      text = to_string(value)
      String.replace(sentence, "%{#{name}}", text)
    end)
  end
end
