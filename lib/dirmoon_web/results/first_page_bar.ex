defmodule DirmoonWeb.Results.FirstPageBar do
  @moduledoc """
  Who holds Google's first pages of a Niche's checked Phrases, drawn as one
  bar in three parts (businesses like yours, the weak Page Types, the rest)
  with a sentence under it (`bar/1`), and the legend of those three parts
  (`legend/1`). The same on the topics view and on a Niche's page.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Format

  @direct_competitor SerpAssessment.direct_competitor()
  @other_page_types SerpAssessment.page_types() -- [@direct_competitor | SerpAssessment.weak_page_types()]

  @direct_forms %{
    one: Map.fetch!(SerpAssessment.page_type_names(), @direct_competitor),
    other: Map.fetch!(SerpAssessment.page_type_plurals(), @direct_competitor)
  }
  @weak_forms %{
    one: SerpAssessment.weak_page_types_phrase(:or, :singular),
    other: SerpAssessment.weak_page_types_phrase(:or, :plural)
  }
  @other_forms %{
    one: Enum.map_join(@other_page_types, ", ", &Map.fetch!(SerpAssessment.page_type_names(), &1)),
    other: Enum.map_join(@other_page_types, ", ", &Map.fetch!(SerpAssessment.page_type_plurals(), &1))
  }
  @direct_note_forms %{one: "is a #{@direct_forms.one}", other: "are #{@direct_forms.other}"}
  @result_forms %{one: "result", other: "results"}

  attr :id, :string, required: true, doc: "the bar's id; the sentence under it is `<id>-note`"

  attr :counts, :map,
    required: true,
    doc: "the first-page counts `%{direct:, weak:, other:, total:}` of a Niche summary, with at least one result"

  @doc "The three-part bar, named for screen readers, and how many results are businesses like yours."
  def bar(%{counts: counts} = assigns) do
    assigns =
      assign(assigns,
        widths: part_widths(counts),
        label: label(counts),
        note: note(counts)
      )

    ~H"""
    <span class="flex flex-col gap-[5px]">
      <span
        id={@id}
        role="img"
        aria-label={@label}
        class="flex h-2.5 overflow-hidden rounded-pill bg-app-selected"
      >
        <span data-part="direct" class="h-full bg-on-app" style={"width: #{@widths.direct}%"}></span>
        <span data-part="weak" class="h-full bg-accent" style={"width: #{@widths.weak}%"}></span>
        <span data-part="other" class="h-full bg-app-line-strong" style={"width: #{@widths.other}%"}></span>
      </span>
      <span id={"#{@id}-note"} class="text-xs text-on-app-muted">{@note}</span>
    </span>
    """
  end

  attr :id, :string,
    required: true,
    doc: "the legend's id; its three entries are `<id>-direct`, `<id>-weak`, `<id>-other`"

  @doc "What each part of the bar stands for."
  def legend(assigns) do
    assigns =
      assign(assigns,
        direct: String.capitalize(@direct_forms.other),
        weak: String.capitalize(SerpAssessment.weak_page_types_phrase(:and, :plural)),
        other: String.capitalize(@other_forms.other)
      )

    ~H"""
    <div id={@id} class="flex flex-wrap gap-x-[22px] gap-y-2 text-[13px] text-on-app-2">
      <span id={"#{@id}-direct"} class="inline-flex items-center gap-2">
        <span aria-hidden="true" class="size-3.5 flex-none rounded-[3px] bg-on-app"></span>
        {@direct} (hard to beat)
      </span>
      <span id={"#{@id}-weak"} class="inline-flex items-center gap-2">
        <span
          aria-hidden="true"
          class="box-border size-3.5 flex-none rounded-[3px] border border-app-good bg-accent"
        ></span>
        {@weak} (a business's page usually beats them)
      </span>
      <span id={"#{@id}-other"} class="inline-flex items-center gap-2">
        <span aria-hidden="true" class="size-3.5 flex-none rounded-[3px] bg-app-line-strong"></span>
        {@other}, such as Yelp or Reddit (hard to beat)
      </span>
    </div>
    """
  end

  defp part_widths(%{direct: direct, weak: weak, total: total}) do
    direct_end = round(direct * 100 / total)
    weak_end = round((direct + weak) * 100 / total)

    %{direct: direct_end, weak: weak_end - direct_end, other: 100 - weak_end}
  end

  defp label(%{direct: direct, weak: weak, other: other, total: total}) do
    "Of #{total} #{Format.plural(total, @result_forms)} on Google's first pages: " <>
      "#{direct} #{Format.plural(direct, @direct_forms)}, " <>
      "#{weak} #{Format.plural(weak, @weak_forms)}, " <>
      "#{other} #{Format.plural(other, @other_forms)}"
  end

  defp note(%{direct: direct, total: total}) do
    "#{direct} of #{total} #{Format.plural(total, @result_forms)} #{Format.plural(direct, @direct_note_forms)}"
  end
end
