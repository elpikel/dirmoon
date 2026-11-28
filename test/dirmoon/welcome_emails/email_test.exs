defmodule Dirmoon.WelcomeEmails.EmailTest do
  use Dirmoon.DataCase, async: false

  alias Dirmoon.Billing
  alias Dirmoon.WelcomeEmails.Email

  test "the Welcome goes to the User from dirmoon's sender with its subject" do
    user = build(:user)

    email = Email.build(user, :welcome, links())

    assert email.to == [{"", user.email}]
    assert email.from == {"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)}
    assert email.subject == "Welcome to dirmoon: test your first idea"
  end

  test "the Guide goes to the User from dirmoon's sender with its subject" do
    user = build(:user)

    email = Email.build(user, :guide, links())

    assert email.to == [{"", user.email}]
    assert email.from == {"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)}
    assert email.subject == "Four checks before you build a business"
  end

  test "the Welcome's HTML says the approved words" do
    document = :user |> build() |> Email.build(:welcome, links()) |> html_document()

    assert document |> LazyHTML.query("[data-part=content]") |> squish() == squish(welcome_words("Open dirmoon"))

    assert document |> LazyHTML.query("[data-part=footer]") |> squish() ==
             squish(welcome_footer() <> " Stop these emails")
  end

  test "the Guide's HTML says the approved words" do
    document = :user |> build() |> Email.build(:guide, links()) |> html_document()

    assert document |> LazyHTML.query("[data-part=content]") |> squish() == squish(guide_words("Test an idea"))
    assert document |> LazyHTML.query("[data-part=footer]") |> squish() == squish(guide_footer() <> " Stop these emails")
  end

  test "the Welcome's plain text says the same words with the links written out" do
    links = links()

    email = :user |> build() |> Email.build(:welcome, links)

    assert squish(email.text_body) ==
             squish("""
             #{welcome_words("Open dirmoon: #{links.app_url}")}
             #{welcome_footer()}
             Stop these emails: #{links.stop_url}
             """)
  end

  test "the Guide's plain text says the same words with the links written out" do
    links = links()

    email = :user |> build() |> Email.build(:guide, links)

    assert squish(email.text_body) ==
             squish("""
             #{guide_words("Test an idea: #{links.app_url}")}
             #{guide_footer()}
             Stop these emails: #{links.stop_url}
             """)
  end

  test "the plain text starts with the headline and numbers the steps one per line" do
    text_body = :user |> build() |> Email.build(:welcome, links()) |> Map.fetch!(:text_body)

    assert String.starts_with?(text_body, "Does anyone search for your idea?\n")
    assert text_body =~ "\n1. Sign in with your email.\n2. Describe your idea"
  end

  test "the button leads to the app and the footer link to the User's stop page" do
    links = links()

    for kind <- [:welcome, :guide] do
      document = :user |> build() |> Email.build(kind, links) |> html_document()

      assert [links.app_url] == document |> LazyHTML.query("[data-part=button] a") |> LazyHTML.attribute("href")
      assert [links.stop_url] == document |> LazyHTML.query("[data-part=footer] a") |> LazyHTML.attribute("href")
    end
  end

  test "the moon mark is loaded from the mark's address next to the word dirmoon" do
    links = links()

    document = :user |> build() |> Email.build(:welcome, links) |> html_document()

    assert [links.mark_url] == document |> LazyHTML.query("[data-part=brand] img") |> LazyHTML.attribute("src")
    assert [""] == document |> LazyHTML.query("[data-part=brand] img") |> LazyHTML.attribute("alt")
    assert document |> LazyHTML.query("[data-part=brand]") |> squish() == "dirmoon"
  end

  test "addresses with characters HTML gives a meaning to reach the email unchanged" do
    links = %{
      app_url: "https://dirmoon.test/app?from=email&kind=\"welcome\"",
      stop_url: "https://dirmoon.test/emails/stop/a<b>&c",
      mark_url: "https://dirmoon.test/images/email-mark.png?v=1&s='2'"
    }

    email = :user |> build() |> Email.build(:welcome, links)
    document = html_document(email)

    assert [links.app_url] == document |> LazyHTML.query("[data-part=button] a") |> LazyHTML.attribute("href")
    assert [links.stop_url] == document |> LazyHTML.query("[data-part=footer] a") |> LazyHTML.attribute("href")
    assert [links.mark_url] == document |> LazyHTML.query("[data-part=brand] img") |> LazyHTML.attribute("src")
    refute email.html_body =~ "<b>"
  end

  test "both emails carry the headers mail programs use to unsubscribe at the User's stop address" do
    links = links()

    for kind <- [:welcome, :guide] do
      email = :user |> build() |> Email.build(kind, links)

      assert email.headers == %{
               "List-Unsubscribe" => "<#{links.stop_url}>",
               "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"
             }
    end
  end

  test "both emails show the prices and number of researches the config holds" do
    use_offer(single_price: "17", monthly_price: "63", monthly_researches: 7)

    for kind <- [:welcome, :guide] do
      email = :user |> build() |> Email.build(kind, links())

      price_line = "One research costs $17. The monthly plan is $63 a month for 7 researches."
      assert squish(email.text_body) =~ price_line
      assert email |> html_document() |> LazyHTML.query("[data-part=content]") |> squish() =~ price_line
    end
  end

  test "a monthly plan of one research says research in the singular" do
    use_offer(monthly_researches: 1)
    %{single_price: single_price, monthly_price: monthly_price} = Billing.offer()

    email = :user |> build() |> Email.build(:welcome, links())

    assert squish(email.text_body) =~
             "One research costs $#{single_price}. The monthly plan is $#{monthly_price} a month for 1 research."
  end

  defp welcome_words(button) do
    """
    Does anyone search for your idea?

    Thanks for creating a dirmoon account. dirmoon answers one question before you build anything: does anyone search for this?

    How to start

    1. Sign in with your email.
    2. Describe your idea in one sentence and pick a country.
    3. dirmoon shows how many times a month people type it into Google, what businesses pay Google for one ad click, and who is on Google's first page. Each topic gets a rating from 0 to 10.

    Already have a website? Paste its address, and dirmoon also reads your site and lists what to fix first.

    #{button}

    #{price_line()}
    """
  end

  defp guide_words(button) do
    """
    Four checks before you build it.

    Most ideas fail because nobody was looking for them. These four checks take a few minutes in dirmoon, and each one answers a question you would otherwise guess at.

    1. Does anyone search for it? dirmoon shows how many times a month people type your idea into Google. No searches means you would have to create the demand yourself.

    2. Is a customer worth money? dirmoon shows what businesses pay Google for one ad click. A high price means others already earn from these customers.

    3. Can you get onto Google's first page? dirmoon lists who is there now. Blogs, forums and directories are easy to pass. Businesses like yours and big portals are hard.

    4. What do competitors charge? Ask, and dirmoon opens your competitors' pages and lists the prices they publish, each with a link.

    Then pick the topic with the best rating, and dirmoon writes a brief for it: the plan and the text for one page, ready to hand to whoever builds your site.

    #{button}

    #{price_line()}
    """
  end

  defp welcome_footer, do: "You get this email because you asked for two emails about using dirmoon."

  defp guide_footer,
    do: "You get this email because you asked for two emails about using dirmoon. This was the second and last one."

  defp price_line do
    %{single_price: single_price, monthly_price: monthly_price, monthly_researches: monthly_researches} = Billing.offer()

    "One research costs $#{single_price}. The monthly plan is $#{monthly_price} a month for #{monthly_researches} researches."
  end

  defp use_offer(overrides) do
    configured = Application.fetch_env!(:dirmoon, Billing)
    Application.put_env(:dirmoon, Billing, Keyword.merge(configured, overrides))
    on_exit(fn -> Application.put_env(:dirmoon, Billing, configured) end)
  end

  defp links do
    %{
      app_url: "https://dirmoon.test/app",
      stop_url: "https://dirmoon.test/emails/stop/#{ExMachina.sequence(:stop_token, &"token-#{&1}")}",
      mark_url: "https://dirmoon.test/images/email-mark.png"
    }
  end

  defp html_document(email), do: LazyHTML.from_document(email.html_body)

  defp squish(%LazyHTML{} = node), do: node |> LazyHTML.text() |> squish()
  defp squish(text) when is_binary(text), do: text |> String.split() |> Enum.join(" ")
end
