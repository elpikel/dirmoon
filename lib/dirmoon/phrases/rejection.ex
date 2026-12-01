defmodule Dirmoon.Phrases.Rejection do
  @moduledoc """
  The reasons a Research Run gives a Rejected Phrase that the screens treat
  apart, owned here so the code that writes them and the code that shows
  the "Searches I left out" view agree without a column of their own.

  Two kinds are stored but not shown as left out:

    * a Phrase beyond the number Step 4 analyses (`beyond_limit/0`) was
      never read by the model, so nothing was decided about it;
    * a Phrase Step 4 sent once as another of its forms, another spelling
      (`spelling_variant/1`) or Google's close variant (`close_variant/1`),
      is not left out: its search is in the results under the kept form.

  Every other Rejected Phrase was read and left out, and is shown under its
  reason, grouped (`heading/1`): the reasons Google can't count a search for
  (`Dirmoon.Phrases.Countable`) are one group, the wording runs stored before
  2026-12-01 for a first page that couldn't be read reads as today's
  (`Dirmoon.Competition.Check.unreadable_first_page_reason/0`), and every
  other reason is its own.
  """

  alias Dirmoon.Competition.Check
  alias Dirmoon.Phrases.Countable

  @beyond_limit "beyond the number of searches I analyse"
  @spelling_variant "another spelling of"
  @close_variant "Google counts this as the same search as"
  @uncountable_heading "Google can't count these searches"
  @earlier_unreadable_reason "Google's first page couldn't be read for this search"

  @doc "The reason of a Phrase Step 4 did not send because it was beyond its limit."
  def beyond_limit, do: @beyond_limit

  @doc "The reason of a Phrase sent once as the spelling `kept_text`."
  def spelling_variant(kept_text), do: "#{@spelling_variant} “#{kept_text}”"

  @doc "The reason of a Phrase sent once as Google's same search `kept_text`."
  def close_variant(kept_text), do: "#{@close_variant} “#{kept_text}”"

  @doc "The reasons, exact, of Rejected Phrases that are not shown as left out."
  def not_left_out_reasons, do: [@beyond_limit]

  @doc "The beginnings of the reasons of Rejected Phrases that are not shown as left out."
  def not_left_out_beginnings, do: [@spelling_variant, @close_variant]

  @doc "The heading a left-out Phrase's `reason` is listed under."
  def heading(@earlier_unreadable_reason), do: Check.unreadable_first_page_reason()

  def heading(reason) when is_binary(reason) do
    if Countable.reason?(reason), do: @uncountable_heading, else: reason
  end
end
