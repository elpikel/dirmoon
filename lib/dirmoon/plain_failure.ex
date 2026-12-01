defmodule Dirmoon.PlainFailure do
  @moduledoc """
  What a screen may say about a failure. A failed Step, Site Scan or Price
  Check keeps its raw error (a service's name, code and message, an
  exception) for the owner, in its `error` column and the log; the
  customer never sees it. Screens say in their own plain words that it
  didn't finish and what to do, and add a cause only when it is one of
  dirmoon's own plain sentences listed here (`cause/1`), which the code
  that fails the work takes from this module.
  """

  alias Dirmoon.AccountRefusal

  @interrupted %{
    step: "The research was interrupted and couldn't finish this step. Try again.",
    site_scan: "My reading of the site was interrupted on my side before it finished.",
    price_check: "The check was interrupted before it finished. Try again."
  }
  @account_refused "dirmoon has a technical problem right now, so I couldn't finish. " <>
                     "The work done so far is kept. Please try again later."
  @site_not_opened "The site could not be opened: none of its addresses answered with a page"
  @new_research "Resuming won't change that: start a new research and describe the business in other words."
  @dead_ends %{
    no_seeds: "I couldn't turn the description into searches Google can count. #{@new_research}",
    no_real_phrases: "Google has no searches for these ideas: people don't type them into Google. #{@new_research}",
    nothing_to_sort:
      "None of the searches I found could be counted, so there is nothing to sort into topics. #{@new_research}"
  }
  @retryable %{
    no_niche: "I couldn't sort the searches into topics this time. Resume and I'll try again."
  }
  @step_reasons Map.merge(@dead_ends, @retryable)
  @plain_causes MapSet.new([@site_not_opened | Map.values(@interrupted) ++ Map.values(@step_reasons)])
  @dead_end_causes MapSet.new(Map.values(@dead_ends))

  @doc """
  The sentence stored as the error of work that no job will finish
  (`Dirmoon.Workers.FailOrphanedWork`), for a `:step`, a `:site_scan` or a
  `:price_check`. A screen shows it as the cause.
  """
  def interrupted(kind), do: Map.fetch!(@interrupted, kind)

  @doc """
  The error of a Site Scan none of whose addresses answered with a page. A
  screen shows it as the cause.
  """
  def site_not_opened, do: @site_not_opened

  @doc """
  The sentence a Step stores as its error when it can't go on for a reason
  of dirmoon's own, which a screen shows as the cause: `:no_seeds` (no
  starting search to look up), `:no_real_phrases` (Google has none for
  the starting searches), `:nothing_to_sort` (no search left for Step 4)
  and `:no_niche` (the model's answer had no topic, which is not stored, so
  a resume asks again).
  """
  def step_reason(key), do: Map.fetch!(@step_reasons, key)

  @doc """
  Whether resuming can get past the stored `error`: false for a failure
  that will repeat the same way (its sentence says to start a new
  research), true for anything else.
  """
  def resume_helps?(error), do: not MapSet.member?(@dead_end_causes, error)

  @doc """
  The cause a screen may show for a stored `error`: the error itself when
  it is one of dirmoon's plain sentences above, "#{@account_refused}" for a
  paid service refusing dirmoon's own account (`Dirmoon.AccountRefusal`,
  which logged an error line for the owner: that is who was told), else `nil` (a service's
  message, an exception or anything unknown is never shown).
  """
  def cause(error) when is_binary(error) do
    cond do
      MapSet.member?(@plain_causes, error) -> error
      AccountRefusal.stored?(error) -> @account_refused
      true -> nil
    end
  end

  def cause(_no_error), do: nil
end
