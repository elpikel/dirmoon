defmodule DirmoonWeb.Results.Figures do
  @moduledoc """
  How the results screen writes a figure that may be unknown: the figure
  itself, or words saying what is missing, never a bare dash.
  """

  alias Dirmoon.Format

  @doc "A monthly Volume, or \"too few to measure\" when Google gives none."
  def volume(nil), do: "too few to measure"
  def volume(number), do: Format.integer(number)

  @doc "An ad click price in its currency, or \"no ads\" when nobody pays for ads on the search."
  def click_price(nil, _currency), do: "no ads"
  def click_price(amount, currency), do: Format.money(amount, currency)

  @doc "A Current Position with one decimal place, or \"not found\" when the site doesn't show up."
  def position(nil), do: "not found"
  def position(position), do: Format.decimal(position, 1)
end
