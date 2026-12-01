defmodule DirmoonWeb.Results.Figures do
  @moduledoc """
  How the results screen writes a figure that may be unknown: the figure
  itself, or a dash when it is missing.
  """

  alias Dirmoon.Format

  @missing "—"

  @doc "What the results screen shows in place of a missing figure."
  def missing, do: @missing

  @doc "A whole number such as a Volume, or the dash."
  def integer_or_missing(nil), do: @missing
  def integer_or_missing(number), do: Format.integer(number)

  @doc "A Current Position with one decimal place, or the dash."
  def position_or_missing(nil), do: @missing
  def position_or_missing(position), do: Format.decimal(position, 1)
end
