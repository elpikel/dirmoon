defmodule Dirmoon.WelcomeEmails.Email do
  @moduledoc """
  Builds a Welcome Email: the Welcome or the Guide, as HTML in the landing
  page's look (`Dirmoon.WelcomeEmails.Look`) with a plain-text copy of the same
  words. The words are held once, as blocks, and both bodies are written from
  them. The price line comes from `Dirmoon.Billing.offer/0`.

  `links` holds the absolute addresses the web layer makes: `app_url` (the
  button), `stop_url` (the User's stop page, also sent in the
  `List-Unsubscribe` header) and `mark_url` (the moon mark's PNG).
  """
  import Swoosh.Email

  alias Dirmoon.Accounts.User
  alias Dirmoon.Billing
  alias Dirmoon.Format
  alias Dirmoon.WelcomeEmails.Look

  @research_forms %{one: "research", other: "researches"}
  @footer "You get this email because you asked for two emails about using dirmoon."

  @doc """
  The Welcome Email of the given kind (`:welcome` or `:guide`) for the User.
  """
  def build(%User{email: address}, kind, %{app_url: _, stop_url: stop_url, mark_url: _} = links) do
    content = content(kind, price_line(Billing.offer()))

    new()
    |> to(address)
    |> from({"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)})
    |> subject(content.subject)
    |> html_body(Look.html(content, links))
    |> text_body(text(content, links))
    |> header("List-Unsubscribe", "<#{stop_url}>")
    |> header("List-Unsubscribe-Post", "List-Unsubscribe=One-Click")
  end

  defp content(:welcome, price_line) do
    %{
      subject: "Welcome to dirmoon: test your first idea",
      preheader: "Thanks for creating a dirmoon account.",
      headline: %{lead: "Does anyone search for", underlined: "your idea?"},
      blocks: [
        %{
          type: :paragraph,
          text:
            "Thanks for creating a dirmoon account. dirmoon answers one question before you build anything: does anyone search for this?"
        },
        %{type: :subheading, text: "How to start"},
        %{
          type: :steps,
          items: [
            "Sign in with your email.",
            "Describe your idea in one sentence and pick a country.",
            "dirmoon shows how many times a month people type it into Google, what businesses pay Google for one ad click, and who is on Google's first page. Each topic gets a rating from 0 to 10."
          ]
        },
        %{
          type: :paragraph,
          text: "Already have a website? Paste its address, and dirmoon also reads your site and lists what to fix first."
        },
        %{type: :button, label: "Open dirmoon"},
        %{type: :paragraph, text: price_line}
      ],
      footer: @footer
    }
  end

  defp content(:guide, price_line) do
    %{
      subject: "Four checks before you build a business",
      preheader: "Most ideas fail because nobody was looking for them.",
      headline: %{lead: "Four checks before you", underlined: "build it."},
      blocks: [
        %{
          type: :paragraph,
          text:
            "Most ideas fail because nobody was looking for them. These four checks take a few minutes in dirmoon, and each one answers a question you would otherwise guess at."
        },
        %{
          type: :checks,
          items: [
            %{
              question: "Does anyone search for it?",
              answer:
                "dirmoon shows how many times a month people type your idea into Google. No searches means you would have to create the demand yourself."
            },
            %{
              question: "Is a customer worth money?",
              answer:
                "dirmoon shows what businesses pay Google for one ad click. A high price means others already earn from these customers."
            },
            %{
              question: "Can you get onto Google's first page?",
              answer:
                "dirmoon lists who is there now. Blogs, forums and directories are easy to pass. Businesses like yours and big portals are hard."
            },
            %{
              question: "What do competitors charge?",
              answer:
                "Ask, and dirmoon opens your competitors' pages and lists the prices they publish, each with a link."
            }
          ]
        },
        %{
          type: :paragraph,
          text:
            "Then pick the topic with the best rating, and dirmoon writes a brief for it: the plan and the text for one page, ready to hand to whoever builds your site."
        },
        %{type: :button, label: "Test an idea"},
        %{type: :paragraph, text: price_line}
      ],
      footer: @footer <> " This was the second and last one."
    }
  end

  defp price_line(%{single_price: single_price, monthly_price: monthly_price, monthly_researches: monthly_researches}) do
    "One research costs $#{single_price}. The monthly plan is $#{monthly_price} a month for " <>
      "#{monthly_researches} #{Format.plural(monthly_researches, @research_forms)}."
  end

  defp text(%{headline: headline, blocks: blocks, footer: footer}, %{app_url: app_url, stop_url: stop_url}) do
    body = Enum.map_join(blocks, "\n\n", &text_block(&1, app_url))

    """
    #{headline.lead} #{headline.underlined}

    #{body}

    #{footer}
    Stop these emails: #{stop_url}
    """
  end

  defp text_block(%{type: :paragraph, text: text}, _app_url), do: text
  defp text_block(%{type: :subheading, text: text}, _app_url), do: text
  defp text_block(%{type: :button, label: label}, app_url), do: "#{label}: #{app_url}"

  defp text_block(%{type: :steps, items: items}, _app_url) do
    items
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {item, number} -> "#{number}. #{item}" end)
  end

  defp text_block(%{type: :checks, items: items}, _app_url) do
    items
    |> Enum.with_index(1)
    |> Enum.map_join("\n\n", fn {item, number} -> "#{number}. #{item.question} #{item.answer}" end)
  end
end
