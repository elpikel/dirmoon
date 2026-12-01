defmodule DirmoonWeb.Results.EvidenceRows do
  @moduledoc """
  Which parts of a Niche's evidence are open on its page, kept by the
  LiveView so that a re-render (a Price Check or the run changing while the
  page is open) never closes a part the User opened nor opens one they
  closed. The parts are the three rows (`:phrases`, `:first_pages`,
  `:prices`) and each checked Phrase's first page (`{:first_page, id}`);
  every one starts closed. The prices row opens by itself once, while a
  Price Check is checking or when it failed, unless the User already opened
  or closed it; a check that finishes while the row is open leaves it open.
  """

  alias Dirmoon.PriceChecks.PriceCheck

  @rows %{"phrases" => :phrases, "first-pages" => :first_pages, "prices" => :prices}
  @first_page_prefix "first-page-"
  @statuses_to_show [:checking, :failed]

  @doc "No part open and none set by the User."
  def new, do: %{}

  @doc """
  The part a `row` param names (`"phrases"`, `"first-pages"`, `"prices"` or
  `"first-page-<id>"`), as `{:ok, part}`, or `:error` for anything else.
  """
  def parse(row) when is_map_key(@rows, row), do: {:ok, Map.fetch!(@rows, row)}

  def parse(@first_page_prefix <> id) do
    case Integer.parse(id) do
      {phrase_id, ""} -> {:ok, {:first_page, phrase_id}}
      _malformed -> :error
    end
  end

  def parse(_unknown), do: :error

  @doc "The `row` param of a part, the one `parse/1` reads."
  def param({:first_page, phrase_id}), do: @first_page_prefix <> Integer.to_string(phrase_id)
  def param(row), do: @rows |> Enum.find(fn {_param, part} -> part == row end) |> elem(0)

  @doc "Opens a closed part and closes an open one."
  def toggle(rows, part), do: Map.put(rows, part, not open?(rows, part))

  @doc "Opens a checked Phrase's first page and the row holding it."
  def open_first_page(rows, phrase_id), do: Map.merge(rows, %{:first_pages => true, {:first_page, phrase_id} => true})

  @doc """
  Opens the prices row for a Price Check the User is waiting for or must
  see (checking or failed) unless the User already opened or closed it.
  """
  def follow_price_check(rows, %PriceCheck{status: status}) when status in @statuses_to_show,
    do: Map.put_new(rows, :prices, true)

  def follow_price_check(rows, _nothing_to_show), do: rows

  @doc "Whether a part is open."
  def open?(rows, part), do: Map.get(rows, part, false)
end
