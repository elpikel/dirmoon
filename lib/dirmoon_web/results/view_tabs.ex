defmodule DirmoonWeb.Results.ViewTabs do
  @moduledoc """
  The row of a report's views ("Answer", "What people look for", "What they
  type", "Searches I left out") on the results screen: each view a tab
  with how many items it holds (none for the answer), the current one
  filled with a lime bar under it and marked `aria-current`. A tab is a
  patch within the live screen, or a dimmed label while the view isn't
  available yet.
  """
  use DirmoonWeb, :html

  @labels %{
    answer: "Answer",
    niches: "What people look for",
    phrases: "What they type",
    rejected: "Searches I left out"
  }

  @doc "The label of one of the views (`DirmoonWeb.Results.Paths.views/0`)."
  def label(view), do: Map.fetch!(@labels, view)

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :count, :integer, default: nil, doc: "how many items the view holds, nil to show none"
  attr :active, :boolean, required: true
  attr :path, :any, required: true, doc: "where the view leads, false when it isn't available yet"

  @doc "One view's tab."
  def tab(%{path: false} = assigns) do
    ~H"""
    <span
      id={@id}
      aria-disabled="true"
      class="inline-flex min-h-target-min items-center gap-2 rounded-control px-3 text-sm font-medium text-on-app-muted opacity-60"
    >
      {@label}<span :if={@count} data-part="count" class="font-mono text-[11px]">{@count}</span>
    </span>
    """
  end

  def tab(assigns) do
    ~H"""
    <.link
      id={@id}
      patch={@path}
      aria-current={@active && "page"}
      class={[
        "relative inline-flex min-h-target-min items-center gap-2 rounded-control px-3 text-sm font-medium no-underline transition-colors duration-150",
        if(@active,
          do: "bg-app-selected text-on-app",
          else: "text-on-app-muted hover:bg-app-selected hover:text-on-app"
        )
      ]}
    >
      {@label}<span
        :if={@count}
        data-part="count"
        class={[
          "font-mono text-[11px]",
          @active && "rounded-pill bg-accent px-[7px] py-0.5 text-ink"
        ]}
      >{@count}</span><span
        :if={@active}
        data-part="current-bar"
        aria-hidden="true"
        class="absolute inset-x-2 bottom-0 h-[3px] rounded-pill bg-accent"
      ></span>
    </.link>
    """
  end
end
