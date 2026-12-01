defmodule Dirmoon.Phrases.Countable do
  @moduledoc """
  Whether Google Ads can count searches for a text, so dirmoon can send it
  to the keyword API's Google Ads endpoints (phrase ideas and search
  volumes). Google Ads refuses a whole request when one of its texts has a
  character it can't take, so every text is checked here before it is sent.

  The check only blocks what is known to be refused: at most 80 characters
  and 10 words, none of the symbols DataForSEO's documentation lists for
  these endpoints (`` , ! @ % ^ ( ) = { } ; ~ ` < > ? \\ | ``), no
  trademark or copyright sign (`™ ® © ℠ ℗`: the owner's run was refused
  for "™") and no emoji or other pictograph (`☕`). Everything else, such
  as `+`, `#`, `・`, `°`, `№` or a no-break or full-width space, is sent; a
  text the service refuses anyway is left out by Step 3 with
  `refused_reason/0`.

  Every reason is a plain sentence for the "Searches I left out" view.
  """

  @max_characters 80
  @max_words 10
  @documented_refused_symbols String.graphemes(",!@%^()={};~`<>?\\|")
  @trademark_symbols ~w(™ ® © ℠ ℗)
  @refused_reason "Google couldn't count this search because of a symbol in it"
  @reason_beginning "Google can't count searches "

  @doc """
  `:ok` when Google Ads can count searches for `text`, else
  `{:error, reason}` with the plain reason it can't.

      iex> Dirmoon.Phrases.Countable.check("c++ kurs")
      :ok

      iex> Dirmoon.Phrases.Countable.check("starbucks reserve ™")
      {:error, "Google can't count searches with a symbol like ™"}
  """
  def check(text) when is_binary(text) do
    cond do
      symbol = first_refused_symbol(text) ->
        {:error, "#{@reason_beginning}with a symbol like #{symbol}"}

      word_count(text) > @max_words ->
        {:error, "#{@reason_beginning}longer than #{@max_words} words"}

      String.length(text) > @max_characters ->
        {:error, "#{@reason_beginning}longer than #{@max_characters} characters"}

      true ->
        :ok
    end
  end

  @doc "Whether a stored rejection reason is one this module gives (`check/1` or `refused_reason/0`)."
  def reason?(reason) when is_binary(reason),
    do: String.starts_with?(reason, @reason_beginning) or reason == @refused_reason

  @doc "Whether Google Ads can count searches for `text` (`check/1` is `:ok`)."
  def countable?(text) when is_binary(text), do: check(text) == :ok

  @doc """
  The reason for a text the keyword API refused although `check/1` let it
  through.
  """
  def refused_reason, do: @refused_reason

  defp first_refused_symbol(text) do
    text
    |> String.codepoints()
    |> Enum.find(&refused_symbol?/1)
  end

  defp refused_symbol?(character) when character in @documented_refused_symbols, do: true
  defp refused_symbol?(character) when character in @trademark_symbols, do: true
  defp refused_symbol?(character), do: Regex.match?(~r/\A\p{Extended_Pictographic}\z/u, character)

  defp word_count(text), do: text |> String.split() |> length()
end
