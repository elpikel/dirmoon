defmodule DirmoonWeb.CustomerCopyTest do
  use ExUnit.Case, async: true

  @customer_facing_globs [
    "lib/dirmoon_web/**/*.{ex,heex}",
    "lib/dirmoon/research/*status_line.ex",
    "lib/dirmoon/research/steps.ex",
    "lib/dirmoon/plain_failure.ex",
    "lib/dirmoon/welcome_emails/**/*.ex",
    "lib/dirmoon/accounts/user_notifier.ex",
    "lib/dirmoon/niches/grouping.ex",
    "lib/dirmoon/niches/recommendation_step.ex",
    "lib/dirmoon/llm/demo.ex",
    "lib/dirmoon/phrases/volumes.ex",
    "lib/dirmoon/phrases/expansion.ex",
    "lib/dirmoon/phrases/current_positions.ex",
    "lib/dirmoon/competition.ex",
    "lib/dirmoon/competition/check.ex",
    "lib/dirmoon/site_scans/**/*.ex",
    "lib/dirmoon/price_checks/**/*.ex"
  ]

  @not_copy_attributes [
    :moduledoc,
    :doc,
    :typedoc,
    :system,
    :naming_rules,
    :grouping_rules,
    :dropping_rules,
    :own_words_rule
  ]
  @address_parameters ["topics"]

  @sort_word ~r/\bsort(s|ing|ed)?\b/i
  @topic_word ~r/\btopics?\b/i

  test "no text a customer can read says sort, sorts or sorting" do
    assert offences(@sort_word) == []
  end

  test "no text a customer can read says topic or topics" do
    assert offences(@topic_word) == []
  end

  @counted_things ~r/(?<!\bone )(?<!\bthe )\bthings? people look for\b/i

  test "no text counts \"things people look for\" as a noun; people are the subject instead" do
    assert offences(@counted_things) == []
  end

  test "the counted-things check catches the noun after a number, a preposition or in plural forms" do
    for text <- [
          "in 7 things people look for.",
          "2 of 4 things people look for",
          "thing people look for",
          "Some things people look for have"
        ] do
      assert copy_with?(text, @counted_things)
    end

    for text <- [
          "Each row is one thing people look for, with all the ways",
          "For everything people look for, I check",
          "What people look for"
        ] do
      refute copy_with?(text, @counted_things)
    end
  end

  test "the checks read copy, not docs, LLM instructions, PubSub topics or a listed address parameter" do
    source = ~S"""
    defmodule Example do
      @moduledoc "Topics are Niches, sorted by Volume."
      @own_words_rule "Never call what you make a topic."
      def subscribe(run), do: Phoenix.PubSub.subscribe(Dirmoon.PubSub, topic(run))
      def ordered(rows), do: rows |> Enum.sort() |> Enum.sort_by(& &1.name)
      def params, do: %{niches: "topics"}
      def forms, do: %{one: "topic", other: "things"}
      def label, do: "All topics"
      def render(assigns), do: ~H"<span>I'm sorting them</span>"
    end
    """

    texts = customer_texts(source)

    assert Enum.filter(texts, &copy_with?(&1, @topic_word)) == ["topic", "All topics"]
    assert Enum.filter(texts, &copy_with?(&1, @sort_word)) == ["<span>I'm sorting them</span>"]
  end

  defp offences(word) do
    for glob <- @customer_facing_globs,
        path <- Path.wildcard(glob),
        text <- customer_texts_in(path),
        copy_with?(text, word),
        do: "#{path}: #{String.slice(String.trim(text), 0, 120)}"
  end

  defp copy_with?(text, word), do: text not in @address_parameters and Regex.match?(word, text)

  defp customer_texts_in(path) do
    if Path.extname(path) == ".heex", do: [File.read!(path)], else: path |> File.read!() |> customer_texts()
  end

  defp customer_texts(source) do
    source
    |> Code.string_to_quoted!()
    |> Macro.prewalk([], fn
      {:@, _meta, [{name, _name_meta, _value}]}, texts when name in @not_copy_attributes -> {nil, texts}
      text, texts when is_binary(text) -> {text, [text | texts]}
      node, texts -> {node, texts}
    end)
    |> elem(1)
    |> Enum.reverse()
  end
end
