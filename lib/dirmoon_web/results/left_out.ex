defmodule DirmoonWeb.Results.LeftOut do
  @moduledoc """
  The view of the searches a run left out ("Searches I left out"): one
  group per reason, largest first (`Dirmoon.Phrases.left_out_by_reason/1`),
  each with how many searches it holds and, once opened, the searches with
  how often each is typed.

  A group opens with a button sending `toggle_left_out`, whose open
  reasons the LiveView keeps.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Format
  alias DirmoonWeb.Results.Report

  attr :reasons, :list, required: true, doc: "`[%{reason:, run_phrases:}]`, largest group first"
  attr :opened, :any, default: MapSet.new(), doc: "the reasons whose searches are shown"

  @doc "Every reason with its searches, or a line saying none was left out."
  def list(%{reasons: []} = assigns) do
    ~H"""
    <p id="left-out-empty" class="m-0 px-[18px] py-4 text-sm text-on-app-muted">
      I left no search out.
    </p>
    """
  end

  def list(assigns) do
    ~H"""
    <ul id="left-out-reasons" class="m-0 flex list-none flex-col p-0">
      <li
        :for={{reason_row, index} <- Enum.with_index(@reasons)}
        id={"left-out-reason-#{index}"}
        class="border-b border-app-line last:border-b-0"
      >
        <button
          type="button"
          id={"left-out-reason-#{index}-toggle"}
          phx-click="toggle_left_out"
          phx-value-reason={reason_row.reason}
          aria-expanded={to_string(MapSet.member?(@opened, reason_row.reason))}
          aria-controls={"left-out-reason-#{index}-searches"}
          class="flex min-h-target-min w-full cursor-pointer items-center justify-between gap-3 px-[18px] py-3.5 text-left transition-colors duration-150 hover:bg-app-selected"
        >
          <span class="min-w-0 text-sm leading-snug font-medium break-words text-on-app">{reason_row.reason}</span>
          <span class="flex flex-none items-center gap-2 font-mono text-[11px] text-on-app-muted">
            <span data-part="count">{Format.integer(length(reason_row.run_phrases))}</span>
            <.icon
              name={
                if(MapSet.member?(@opened, reason_row.reason),
                  do: "hero-chevron-up-mini",
                  else: "hero-chevron-down-mini"
                )
              }
              class="size-4"
            />
          </span>
        </button>
        <ul
          :if={MapSet.member?(@opened, reason_row.reason)}
          id={"left-out-reason-#{index}-searches"}
          class="m-0 flex list-none flex-col border-t border-app-line bg-app-bg p-0"
        >
          <li
            :for={run_phrase <- reason_row.run_phrases}
            id={"rejected-phrases-#{run_phrase.id}"}
            class="flex flex-col gap-1 border-b border-app-line px-[18px] py-3 last:border-b-0"
          >
            <span class="text-sm leading-snug break-words text-on-app">{run_phrase.phrase.phrase}</span>
            <span class="font-mono text-[11px] text-on-app-muted">{typed_words(run_phrase)}</span>
          </li>
        </ul>
      </li>
    </ul>
    """
  end

  defp typed_words(run_phrase), do: Report.typed_words(run_phrase.metrics)
end
