defmodule Dirmoon.Competition.SerpAssessment do
  @moduledoc """
  How one Research Run reads a Phrase's SERP Snapshot: the Page Type of each
  result (`labels`, maps with `"position"` and `"page_type"`) and the
  competition `verdict`. Per run, so per Account: labels depend on the
  business, so they never go into the shared snapshot. `reused_snapshot`
  says whether the run took a fresh snapshot another fetch had stored
  instead of buying one.
  """
  use Ecto.Schema

  alias Dirmoon.Competition.SerpSnapshot
  alias Dirmoon.Phrases.Phrase
  alias Dirmoon.Research.Run

  @direct_competitor :direct_competitor
  @page_types [@direct_competitor, :directory, :forum, :portal, :blog]
  @weak_page_types [:blog, :forum, :directory]
  @verdicts [:weak, :medium, :strong]
  @page_type_plurals %{
    direct_competitor: "businesses like yours",
    directory: "business directories",
    forum: "forums",
    portal: "big portals",
    blog: "guides and blogs"
  }

  @page_type_names %{
    direct_competitor: "business like yours",
    directory: "business directory",
    forum: "forum",
    portal: "big portal",
    blog: "guide or blog"
  }

  schema "serp_assessments" do
    field :labels, {:array, :map}, default: []
    field :verdict, Ecto.Enum, values: @verdicts
    field :reused_snapshot, :boolean, default: false

    belongs_to :run, Run
    belongs_to :phrase, Phrase, foreign_key: :keyword_id
    belongs_to :serp_snapshot, SerpSnapshot

    timestamps(type: :utc_datetime)
  end

  def page_types, do: @page_types

  @doc "The Page Type of a business offering the same as the run's business."
  def direct_competitor, do: @direct_competitor

  @doc "The Page Types that make a top 10 easy to break into: blogs, forums and directories."
  def weak_page_types, do: @weak_page_types

  def verdicts, do: @verdicts

  @doc "The plural of each Page Type, as screens name who holds a top 10 (`blog` → \"guides and blogs\")."
  def page_type_plurals, do: @page_type_plurals

  @doc "The name of each Page Type for one result (`blog` → \"guide or blog\")."
  def page_type_names, do: @page_type_names

  @doc """
  The weak Page Types in one list for a sentence, each name split at its own
  "and"/"or" and the last joined by `conjunction`: `weak_page_types_phrase(:and, :plural)`
  → "guides, blogs, forums and business directories", `(:or, :singular)` →
  "guide, blog, forum or business directory".
  """
  def weak_page_types_phrase(conjunction, number) when conjunction in [:and, :or] and number in [:singular, :plural] do
    names = names_by_number(number)

    @weak_page_types
    |> Enum.flat_map(&(names |> Map.fetch!(&1) |> String.split([" and ", " or "])))
    |> join_with(conjunction)
  end

  defp names_by_number(:singular), do: @page_type_names
  defp names_by_number(:plural), do: @page_type_plurals

  defp join_with([_first, _second | _rest] = words, conjunction) do
    {init, [last]} = Enum.split(words, -1)
    Enum.join(init, ", ") <> " #{conjunction} " <> last
  end
end
