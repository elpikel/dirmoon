defmodule DirmoonWeb.Results.AskedAbout do
  @moduledoc """
  What the owner asked about, shown in the results screen's status row once
  the results are ready: the lead "You asked:", the run's description, then
  its Market ("Gdańsk, Poland · Polish") and, for an Existing Site run, its
  domain.

  The description is clamped (two lines from 640px up, four on a phone)
  with its full text in the `title`. A long description (`long?/1`) also
  gets a "Show all" / "Show less" button sending `toggle_description`,
  whose state the LiveView keeps.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Research.Run
  alias Dirmoon.WebPage.HostName
  alias DirmoonWeb.RunDisplay

  @long_description_length 160
  @long_description_lines 2

  attr :run, Run, required: true
  attr :expanded?, :boolean, required: true, doc: "whether a long description is shown in full"

  @doc "The lead, the description and the Market line, for the status row's slot."
  def asked_about(assigns) do
    assigns = assign(assigns, :long?, long?(assigns.run.description))

    ~H"""
    <span id="run-asked" class="flex min-w-0 flex-col gap-1">
      <span class="text-xs font-normal text-on-app-muted">You asked:</span>
      <span
        id="run-description"
        title={@run.description}
        class={[
          "leading-snug break-words whitespace-pre-line text-on-app",
          not @expanded? && "line-clamp-4 sm:line-clamp-2"
        ]}
      >{@run.description}</span>
      <span class="flex flex-wrap items-center gap-x-3 gap-y-0.5 font-mono text-[11px] font-normal text-on-app-muted">
        <span id="run-market" class="break-words">{RunDisplay.market(@run)}</span>
        <span :if={@run.mode == :existing_site} id="run-domain" class="break-all">
          {HostName.to_unicode(@run.domain)}
        </span>
        <button
          :if={@long?}
          id="run-description-toggle"
          type="button"
          phx-click="toggle_description"
          aria-controls="run-description"
          aria-expanded={to_string(@expanded?)}
          class="inline-flex min-h-target-min cursor-pointer items-center border-0 bg-transparent p-0 font-sans text-xs text-on-app-2 underline decoration-app-line-strong underline-offset-2 transition-colors duration-150 hover:text-on-app hover:decoration-on-app"
        >
          {if @expanded?, do: "Show less", else: "Show all"}
        </button>
      </span>
    </span>
    """
  end

  @doc """
  Whether a description is long enough to be clamped: over
  #{@long_description_length} characters or more than
  #{@long_description_lines} lines.
  """
  def long?(description) when is_binary(description) do
    String.length(description) > @long_description_length or
      description |> String.split("\n") |> length() > @long_description_lines
  end
end
