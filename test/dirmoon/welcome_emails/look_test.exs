defmodule Dirmoon.WelcomeEmails.LookTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.WelcomeEmails
  alias Dirmoon.WelcomeEmails.Email
  alias Dirmoon.WelcomeEmails.Look

  @hex_colour ~r/#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?(?:[0-9a-fA-F]{2})?\b/

  test "every colour of the email look equals the token of the same name in tokens.css" do
    tokens = tokens()

    for {name, value} <- Look.colours() do
      token = "--" <> String.replace(Atom.to_string(name), "_", "-")
      assert Map.fetch(tokens, token) == {:ok, value}, "#{name} is not #{token}"
    end
  end

  test "the email look holds the colours its page, card, text, button and underline need" do
    assert Look.colours() |> Map.keys() |> Enum.sort() ==
             Enum.sort([:page, :white, :ink, :text, :text_muted, :line, :accent])
  end

  test "both emails use no hex colour outside the email look's colours" do
    colours = Look.colours() |> Map.values() |> MapSet.new()

    for kind <- WelcomeEmails.kinds() do
      html_body = html_body(kind)
      used = @hex_colour |> Regex.scan(html_body) |> List.flatten() |> MapSet.new()

      assert MapSet.size(used) > 0
      assert MapSet.subset?(used, colours), "#{kind} uses #{inspect(MapSet.difference(used, colours))}"
    end
  end

  test "every style is written inline: no style sheet and no classes" do
    for kind <- WelcomeEmails.kinds() do
      document = document(kind)

      assert document |> LazyHTML.query("style") |> Enum.empty?()
      assert document |> LazyHTML.query("link") |> Enum.empty?()
      assert document |> LazyHTML.query("[class]") |> Enum.empty?()
      refute html_body(kind) =~ "var(--"
    end
  end

  test "the email sits on the page colour in a table at most 600px wide and asks for a light scheme" do
    colours = Look.colours()
    document = document(:welcome)

    assert style(document, "body") =~ "background-color:#{colours.page}"
    assert ["600"] = document |> LazyHTML.query("table[data-part=frame]") |> LazyHTML.attribute("width")
    assert style(document, "table[data-part=frame]") =~ "max-width:600px"
    assert ["light"] = document |> LazyHTML.query("meta[name=color-scheme]") |> LazyHTML.attribute("content")
    assert style(document, "body") =~ "font-family:Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto"
  end

  test "a hidden preheader carries the email's first sentence" do
    assert :welcome |> document() |> LazyHTML.query("[data-part=preheader]") |> squish() ==
             "Thanks for creating a dirmoon account."

    assert :guide |> document() |> LazyHTML.query("[data-part=preheader]") |> squish() ==
             "Most ideas fail because nobody was looking for them."

    assert style(document(:welcome), "[data-part=preheader]") =~ "display:none"
  end

  test "the content is a white card with a 1px line border and rounded corners" do
    colours = Look.colours()
    card_style = style(document(:welcome), "[data-part=card]")

    assert card_style =~ "background-color:#{colours.white}"
    assert card_style =~ "border:1px solid #{colours.line}"
    assert card_style =~ ~r/border-radius:\d+px/
  end

  test "the mark and the wordmark sit at the top in heavy ink type" do
    colours = Look.colours()
    document = document(:welcome)

    assert style(document, "[data-part=brand]") =~ "color:#{colours.ink}"
    assert style(document, "[data-part=brand]") =~ "font-weight:800"
    assert ["32"] = document |> LazyHTML.query("[data-part=brand] img") |> LazyHTML.attribute("width")
    assert ["32"] = document |> LazyHTML.query("[data-part=brand] img") |> LazyHTML.attribute("height")
  end

  test "the headline is heavy ink type with tight letter-spacing and its last phrase underlined in lime" do
    colours = Look.colours()

    for {kind, underlined} <- [welcome: "your idea?", guide: "build it."] do
      document = document(kind)
      headline_style = style(document, "[data-part=headline]")

      assert headline_style =~ "color:#{colours.ink}"
      assert headline_style =~ "font-weight:800"
      assert headline_style =~ ~r/letter-spacing:-\d/
      assert document |> LazyHTML.query("[data-part=headline] [data-part=underline]") |> squish() == underlined
      assert style(document, "[data-part=underline]") =~ ~r/border-bottom:\d+px solid #{colours.accent}/
    end
  end

  test "the body paragraphs are in the text colour" do
    colours = Look.colours()
    paragraphs = :welcome |> document() |> LazyHTML.query("[data-part=content] p")

    refute Enum.empty?(paragraphs)

    for paragraph <- paragraphs do
      assert paragraph |> LazyHTML.attribute("style") |> hd() =~ "color:#{colours.text}"
    end
  end

  test "the one button is a dark padded link in a table cell, rounded and at least 44px tall" do
    colours = Look.colours()
    document = document(:welcome)
    link_style = style(document, "[data-part=button] td a")

    assert document |> LazyHTML.query("a[data-part=button], [data-part=button]") |> Enum.count() == 1
    assert style(document, "[data-part=button] td") =~ "background-color:#{colours.ink}"
    assert style(document, "[data-part=button] td") =~ "border-radius:10px"
    assert link_style =~ "color:#{colours.white}"
    assert link_style =~ "display:inline-block"
    assert link_style =~ "border-radius:10px"

    [_, vertical_padding] = Regex.run(~r/padding:(\d+)px \d+px/, link_style)
    [_, line_height] = Regex.run(~r/line-height:(\d+)px/, link_style)
    assert 2 * String.to_integer(vertical_padding) + String.to_integer(line_height) >= 44
  end

  test "the footer is small muted text with the stop link underlined" do
    colours = Look.colours()
    document = document(:guide)

    assert style(document, "[data-part=footer]") =~ "color:#{colours.text_muted}"
    assert style(document, "[data-part=footer]") =~ ~r/font-size:1[2-3]px/
    assert style(document, "[data-part=footer] a") =~ "text-decoration:underline"
    assert style(document, "[data-part=footer] a") =~ "color:#{colours.text_muted}"
  end

  defp tokens do
    ~r/(--[a-z0-9-]+):\s*(#[0-9A-Fa-f]{6})\s*;/
    |> Regex.scan(File.read!("assets/css/tokens.css"), capture: :all_but_first)
    |> Map.new(fn [name, value] -> {name, value} end)
  end

  defp html_body(kind) do
    links = %{
      app_url: "https://dirmoon.test/app",
      stop_url: "https://dirmoon.test/emails/stop/token",
      mark_url: "https://dirmoon.test/images/email-mark.png"
    }

    :user |> build() |> Email.build(kind, links) |> Map.fetch!(:html_body)
  end

  defp document(kind), do: kind |> html_body() |> LazyHTML.from_document()

  defp style(document, selector) do
    [style] = document |> LazyHTML.query(selector) |> LazyHTML.attribute("style")
    style
  end

  defp squish(node), do: node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
