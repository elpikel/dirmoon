defmodule DirmoonWeb.OfferDisplay do
  @moduledoc """
  The words for the two ways to pay and for what a research includes, built
  from `Dirmoon.Billing.offer/0`. The landing page's pricing section and the
  Billing screen both render them, each in its own markup, so the two screens
  never say different things about the offer.
  """

  alias Dirmoon.Format

  @research_forms %{one: "research", other: "researches"}
  # The landing page speaks to someone who hasn't used dirmoon yet: there a
  # research is a "validation", the word its headline uses.
  @validation_forms %{one: "validation", other: "validations"}
  @month_forms %{one: "month", other: "months"}
  @price_check_forms %{one: "competitor price check", other: "competitor price checks"}

  @doc """
  The one-off Single Research: its name, price, price note, how long it
  stays valid and one line. `summary` and `validity` are what the landing
  page shows under the price.
  """
  def single_research(%{single_price: price, single_valid_months: months}) do
    months_words = "#{months} #{Format.plural(months, @month_forms)}"

    %{
      name: "One research",
      price: usd(price),
      price_note: "paid once",
      summary: "One validation",
      validity: "Valid for #{months_words}",
      details: "To try dirmoon. Valid for #{months_words} from the day you pay."
    }
  end

  @doc """
  The Bundle (ADR-0005): its name, price, price note, how long its
  researches stay valid and one line saying they are valid for the
  configured months from the day of payment. `summary` and `validity` are
  what the landing page shows under the price.
  """
  def bundle(%{bundle_price: price, bundle_researches: researches, bundle_valid_months: months}) do
    researches_words = "#{researches} #{Format.plural(researches, @research_forms)}"
    months_words = "#{months} #{Format.plural(months, @month_forms)}"

    %{
      name: "Bundle of #{researches_words}",
      price: usd(price),
      price_note: "paid once",
      summary: "#{researches} #{Format.plural(researches, @validation_forms)}",
      validity: "Valid for #{months_words}",
      details: "#{researches_words}, valid for #{months_words} from the day you pay. #{lost_sentence(researches)}"
    }
  end

  @doc """
  What one research includes: its Price Check cap. The Brief cap
  (`briefs_per_research`) is shown nowhere: the app no longer writes Briefs.
  """
  def research_includes(%{price_checks_per_research: price_checks}) do
    ["Up to #{price_checks} #{Format.plural(price_checks, @price_check_forms)}"]
  end

  defp usd(price), do: "$" <> price

  defp lost_sentence(1), do: "A research you haven't used by then is lost."
  defp lost_sentence(_researches), do: "Researches you haven't used by then are lost."
end
