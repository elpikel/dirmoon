defmodule Dirmoon.Niches.ClickValue do
  @moduledoc """
  Whether a visitor is worth money, judged from what businesses pay Google
  for one ad click on a search (its CPC), worked out when shown and never
  stored: `:yes` from `click_price_worth_from`, `:a_little` from
  `click_price_little_from`, `:hardly` below it, and `:no_ads` when nobody
  pays for ads on it (`config :dirmoon, Dirmoon.Niches`).

  The cut-offs are in USD, the only currency the keyword API reports
  (`Dirmoon.DataForSEO`). A price in any other currency is not compared
  with them: its band is `:unknown`, and a screen states the price without
  judging it.
  """

  @click_currency "USD"

  @doc "The band of a click price in `currency`, with the configured cut-offs."
  def band(cpc, currency), do: band(cpc, currency, cut_offs())

  @doc "The band of a click price in `currency`, with the given cut-offs (`cut_offs/0`)."
  def band(nil, _currency, _cut_offs), do: :no_ads

  def band(%Decimal{} = cpc, @click_currency, %{little_from: little_from, worth_from: worth_from}) do
    cond do
      Decimal.compare(cpc, worth_from) != :lt -> :yes
      Decimal.compare(cpc, little_from) != :lt -> :a_little
      true -> :hardly
    end
  end

  def band(%Decimal{}, _other_currency, _cut_offs), do: :unknown

  @doc "The configured cut-offs: `%{little_from: Decimal, worth_from: Decimal}`, in USD."
  def cut_offs do
    configured = Application.fetch_env!(:dirmoon, Dirmoon.Niches)

    %{
      little_from: configured |> Keyword.fetch!(:click_price_little_from) |> Decimal.new(),
      worth_from: configured |> Keyword.fetch!(:click_price_worth_from) |> Decimal.new()
    }
  end
end
