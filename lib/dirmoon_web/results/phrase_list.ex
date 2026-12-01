defmodule DirmoonWeb.Results.PhraseList do
  @moduledoc """
  The view of a run's kept searches ("What they type"): each search, its
  figures in words (`DirmoonWeb.Results.Report` `kept_rows`), a Quick Win
  pill when it is one and the Niche it is part of; when the list stops short
  of all of them, how many it shows. The results screen streams the rows.
  """
  use DirmoonWeb, :html

  alias DirmoonWeb.Results.NicheEvidence

  attr :id, :string, required: true
  attr :rows, :any, required: true, doc: "the stream of the kept rows"
  attr :shown, :integer, required: true, doc: "how many rows the list holds"
  attr :total, :integer, required: true, doc: "how many searches the run kept"
  attr :empty, :string, required: true, doc: "what the list says when it is empty"

  @doc "The searches, or the empty line, and how many are shown when not all are."
  def list(assigns) do
    ~H"""
    <ul id={@id} phx-update="stream" class="m-0 flex list-none flex-col p-0">
      <li id={"#{@id}-empty"} class="hidden px-[18px] py-4 text-sm text-on-app-muted only:block">
        {@empty}
      </li>
      <li
        :for={{dom_id, row} <- @rows}
        id={dom_id}
        class="flex flex-col gap-1.5 border-b border-app-line px-[18px] py-3.5 last:border-b-0"
      >
        <span class="text-sm leading-snug font-medium break-words text-on-app">{row.phrase}</span>
        <span class="flex flex-wrap items-center gap-2 font-mono text-[11px] text-on-app-muted">
          {row.figures}<NicheEvidence.quick_win_pill :if={row.quick_win?} id={"#{dom_id}-quick-win"} />
        </span>
        <span :if={row.note} class="text-xs break-words text-on-app-2">{row.note}</span>
      </li>
    </ul>
    <p :if={@total > @shown} class="m-0 px-[18px] py-3.5 font-mono text-[11px] text-on-app-muted">
      Showing the first {@shown} of {@total}.
    </p>
    """
  end
end
