defmodule Dirmoon.Phrases.CountableTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Phrases.Countable

  doctest Countable

  test "letters with accents, digits, spaces and ordinary punctuation are countable" do
    for text <- ["kawiarnia w gdańsku", "café 24/7", "rock'n'roll", "b&b kraków", "coca-cola 0.5 l", "ﾗｰﾒﾝ 東京", "l’été"] do
      assert Countable.check(text) == :ok
      assert Countable.countable?(text)
    end
  end

  test "a text with a symbol Google Ads refuses names the first such symbol" do
    for {text, symbol} <- [
          {"starbucks reserve ™", "™"},
          {"lego® city", "®"},
          {"© prawa autorskie", "©"},
          {"kawa, herbata", ","},
          {"kawa!", "!"},
          {"kawa (palona)", "("},
          {"kawa = herbata", "="},
          {"a@b kawa", "@"},
          {"50% taniej", "%"},
          {"czy warto?", "?"},
          {"a|b", "|"},
          {"kawa ☕", "☕"},
          {"pizza 🍕", "🍕"},
          {"brand℠", "℠"},
          {"℗ 2024", "℗"}
        ] do
      assert Countable.check(text) == {:error, "Google can't count searches with a symbol like #{symbol}"}
      refute Countable.countable?(text)
    end
  end

  test "ordinary searches from Google's own ideas pass: plus and hash signs, a katakana middle dot, degree and numero signs, Unicode spaces" do
    for text <- [
          "c++ kurs",
          "c#",
          "f#",
          "1+1",
          "ディズニー・ランド",
          "kawa\u3000ziarnista",
          "kawa\u00A0ziarnista",
          "pizza 450°",
          "школа № 5"
        ] do
      assert Countable.check(text) == :ok
    end
  end

  test "a text of more than ten words is not countable" do
    text = Enum.map_join(1..11, " ", &"słowo#{&1}")

    assert Countable.check(text) == {:error, "Google can't count searches longer than 10 words"}
  end

  test "a text of more than eighty characters is not countable" do
    text = String.duplicate("a", 81)

    assert Countable.check(text) == {:error, "Google can't count searches longer than 80 characters"}
    assert Countable.check(String.duplicate("a", 80)) == :ok
  end

  test "a text the keyword API refused anyway has its own plain reason" do
    assert Countable.refused_reason() == "Google couldn't count this search because of a symbol in it"
  end
end
