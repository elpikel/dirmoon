defmodule Dirmoon.Niches.Grouping do
  @moduledoc """
  Step 4: the LLM drops the run's Phrases that are outside the business and
  groups the rest into Niches by search intent. The model sees each Phrase
  as its RunPhrase id, text and country Volume, and answers with ids only, so
  it can never add a Phrase: ids the run doesn't have are ignored. The
  answer is cleaned inside the ledger call, so only a usable answer is
  recorded and a retry asks again.

  Only the `grouping_phrase_limit` Phrases with the highest Volume
  (`config :dirmoon, grouping_phrase_limit:`) are sent; the rest are
  rejected as "beyond the number of searches I analyse". Phrases that differ only in Polish
  letters ("wypozyczalnia lyzew", "wypożyczalnia łyżew") are one search to
  Google, which reports the same combined Volume for each: only the spelling
  with the most Polish letters is sent, and the others are rejected as its
  spelling variants, so a Niche's Volume counts the search once. The
  Phrases Step 3 left out because Google couldn't count them
  (`Dirmoon.Phrases.Volumes.left_out_in_output/1`) are never sent and stay
  rejected with Step 3's reason.

  Google's close variants of one search are sent once too. The keyword API
  reports one figure for all the forms Google treats as one search ("coffee
  roastery", "roaster coffee", "a coffee roaster"), so they arrive as
  separate Phrases with the same Volume, CPC and Trend. Same figures alone
  are not enough (unrelated searches with few searches often share flat
  figures), so the words must agree too. The rule needs no word list per
  language:

    * Only Phrases with at least one search a month in the place the run
      is judged on (`Phrases.judged_place/1`) take part; a Volume of 0 or
      none never merges.
    * Each Phrase's words are split on anything that isn't a letter, mark
      or digit and lower-cased. A word with a digit ("2", "24h") or in a
      script written without spaces or with very short words (Chinese,
      Japanese, Korean, Thai, Lao, Khmer, Myanmar) counts whole. Of the
      rest, a word of up to three letters is a short word ("and", "me",
      "car", "dla"); a longer one counts as its first five letters, so
      endings don't ("roaster", "roasters", "roastery"; "serwis",
      "serwisy").
    * A group is the Phrases with the same `Demand.figures_key/1` (the key
      Demand already counts once) and the same set of long words, order and
      repeats aside. A Phrase with no long word groups only with Phrases
      with exactly its short words.
    * In a group, the kept Phrase is the one with fewest short words, then
      the one a person most plausibly types: no repeated word, then fewest
      words, then shortest, then the earlier in the list (highest Volume,
      then by text). The Phrases whose short words include all of the kept
      one's are its variants ("coffee and roaster" and "a coffee roaster"
      of "coffee roastery"); the rest ("van hire london" beside "car hire
      london", "spa near me" beside "gym near me") are grouped again the
      same way, so every outcome is fixed and a re-run sends the same
      request.

  A variant is rejected as "Google counts this as the same search as
  “…”" when its kept Phrase ends in a Niche; when the kept one is itself
  left out, the variant shares its reason (beyond the limit, or the
  model's), or, when the model left the kept one out of every Niche, it is
  left out the same way.

  Before it asks the model, the Step reports
  how many Phrases it sends (`Research.report_progress/3`). A Niche name longer than
  `Niche.max_name_length/0` is cut to that length.

  The Phrases are in the run's market language; the model writes what the
  owner reads (Niche names, intents, Readings and rejection reasons) in
  English. A Niche name says what the people searching look for, in the
  description's own words for the business's subject, with the place the
  Phrases name, so the owner understands it without opening the Niche.
  """

  alias Dirmoon.Format
  alias Dirmoon.LLM
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.Demand
  alias Dirmoon.Phrases.Rejection
  alias Dirmoon.Phrases.Volumes
  alias Dirmoon.PlainFailure
  alias Dirmoon.Research
  alias Dirmoon.Research.Ledger
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.Steps
  alias Dirmoon.Spelling
  alias Dirmoon.WebPage.HostName

  @step_number Steps.number!(:filter_and_group)
  @volumes_step_number Steps.number!(:volumes)
  @no_phrases_error PlainFailure.step_reason(:nothing_to_sort)
  @no_niche_error PlainFailure.step_reason(:no_niche)
  @joining_word_length 3
  @stem_length 5
  @default_rejection_reason "the AI left it out without a reason"
  @left_out_forms %{one: "search", other: "searches"}

  @system """
  You are an SEO specialist. You get a list of phrases people really type into Google. \
  You drop the phrases outside the business and group the rest into as few niches as they need. \
  You point to phrases only by their ids from the list and never add new phrases. \
  You write everything you say about the phrases in English. \
  You answer only in JSON that matches the schema.\
  """

  @naming_rules """
  Name each niche so a small-business owner understands the name without opening the niche. \
  The name says what the people searching are looking for, in plain English, and names the thing itself \
  in the words the business description uses for it, not in words of your own. \
  Never use an idiom, a metaphor or a shorthand the description doesn't use, a marketing word, \
  or a label that leaves the thing out (such as "Prices" or "Local offers"). \
  When a niche is about a named place, the name includes it. \
  When two niches differ by a place, or by a detail that earned a niche of its own, their names show that difference: \
  the general niche gets the plain name of the thing, and only the niche about a named place adds the place. \
  A name never says what it lacks and never carries a note in brackets. \
  Write the name in sentence case, without a full stop at the end, as short as it can be while it still names the thing. \
  Examples from an unrelated business that bakes wedding cakes, never to be copied: \
  "Big-day bakes" → "Wedding cakes to order"; \
  "Prices" → "Wedding cake prices in Leeds"; \
  "Leeds" and "Nearby" → "Wedding cakes in Leeds" and "Wedding cakes to order".\
  """

  @own_words_rule "Never call what you make a topic, group, theme, segment, category or cluster, " <>
                    "and never say you sorted or grouped anything; use such a word only when it is the thing " <>
                    "the customers themselves search for (say, people looking for blog topics)."

  @grouping_rules """
  Make as few niches as the phrases need. A niche is one thing customers want that the business could answer \
  with one page. Each phrase's monthly volume is in brackets: use it to see which phrases are the general ones \
  for a thing and which are rare. \
  A phrase that differs from the general phrases for a thing only by a detail goes into the same niche as them: \
  an amount or size, a price word (cheap, affordable), a ranking word (best, top), \
  a use (for a birthday, as a gift) or a quality word (handmade, luxury). A detail gets a niche of its own \
  only when its phrases together are typed about a quarter as often as the whole niche or more. \
  A phrase that names the country or the whole area the business serves counts as naming no place. \
  Never make a niche for one or two rarely typed phrases, not even for a named place: put them in the closest niche. \
  A separate niche is for a different thing wanted: a different product or service, \
  buying rather than learning how to do it, or a named place whose phrases are typed often enough by the rule above. \
  Examples from an unrelated business that bakes wedding cakes, never to be copied: \
  "wedding cake", "cheap wedding cake", "3 tier wedding cake" and "wedding cake for 50 guests" are one niche; \
  "wedding cakes leeds" is another (a named place); "how to stack a wedding cake" is another (learning how, not buying).\
  """

  @dropping_rules """
  Drop a phrase only when it asks for a different product or service than the business offers, \
  names another business, or names another country or city than the one the business serves. \
  Never drop a phrase over a size, an amount, how often, a delivery day or a price, \
  even when the description names a different one: it goes into the niche for that thing. \
  Give each dropped phrase a short reason. Use the same reason sentence for every phrase dropped for the same cause, \
  and keep to a handful of different reasons. \
  Example from the wedding-cake business: every phrase naming another bakery gets "Looks for another bakery by name".\
  """

  @schema %{
    type: "object",
    properties: %{
      niches: %{
        type: "array",
        items: %{
          type: "object",
          properties: %{
            name: %{type: "string"},
            intent: %{type: "string"},
            reading: %{type: "string"},
            phrase_ids: %{type: "array", items: %{type: "integer"}}
          },
          required: ["name", "intent", "reading", "phrase_ids"]
        }
      },
      rejected: %{
        type: "array",
        items: %{
          type: "object",
          properties: %{phrase_id: %{type: "integer"}, reason: %{type: "string"}},
          required: ["phrase_id", "reason"]
        }
      }
    },
    required: ["niches", "rejected"]
  }

  @doc """
  Filters and groups the run's Phrases and stores the Niches
  (`Dirmoon.Niches.store_grouping/2`). Every Phrase of the run is sent,
  whatever an earlier pass decided about it, because storing decides them
  all again; so a re-run sends the same request and reuses the recorded
  answer.

  Returns `{:ok, %{result: "Found 9, left out 37 searches", output: %{"niches" => 9, "kept" => 263, "rejected" => 137, "left_out" => 37}}}`:
  `"rejected"` counts every Phrase the step rejected, `"left_out"` and the
  line only those it read and left out (`Phrases.count_kept_and_left_out/1`).
  `{:error, PlainFailure.step_reason(:nothing_to_sort)}`, `{:error, PlainFailure.step_reason(:no_niche)}`
  or the LLM's `{:error, reason}`.
  """
  def group(%Run{} = run) do
    left_out_by_volumes = left_out_by_volumes(run)
    left_out_ids = MapSet.new(left_out_by_volumes, & &1.phrase_id)

    run_phrases = Phrases.list_for_run(run)
    place = Phrases.judged_place(run)

    {unique_spellings, spelling_variants} =
      run_phrases
      |> Enum.reject(&MapSet.member?(left_out_ids, &1.id))
      |> split_spelling_variants()

    {unique_phrases, close_variants} = split_close_variants(unique_spellings, place)
    {sent_phrases, phrases_beyond_limit} = Enum.split(unique_phrases, phrase_limit())

    rejected_unsent = rejected_unsent(phrases_beyond_limit, spelling_variants) ++ left_out_by_volumes
    beyond_limit_ids = MapSet.new(phrases_beyond_limit, & &1.id)

    with {:ok, phrases} <- phrases_to_send(sent_phrases),
         :ok <- Research.report_progress(run, @step_number, %{total: length(phrases)}),
         request = request(run, phrases),
         {:ok, answer} <-
           Ledger.fetch(run, %{service: "llm", operation: "filter_and_group", request: request}, fn ->
             cleaned_grouping(request)
           end),
         {:ok, counts} <-
           Niches.store_grouping(
             run,
             grouping(answer, rejected_unsent ++ close_variant_rejections(close_variants, answer, beyond_limit_ids))
           ) do
      counts = Map.put(counts, :left_out, Phrases.count_kept_and_left_out(run).left_out)
      {:ok, %{result: result_line(counts), output: output(counts)}}
    end
  end

  # Keeps the list's order. Of the spellings of one phrase, the one with the
  # most Polish letters stays (the first of them on a tie).
  defp split_spelling_variants(run_phrases) do
    kept_by_spelling =
      run_phrases
      |> Enum.group_by(&Spelling.without_diacritics(&1.phrase.phrase))
      |> Map.new(fn {spelling, variants} ->
        {spelling, Enum.max_by(variants, &Spelling.diacritic_count(&1.phrase.phrase))}
      end)

    {kept, variants} =
      Enum.split_with(run_phrases, fn run_phrase ->
        Map.fetch!(kept_by_spelling, Spelling.without_diacritics(run_phrase.phrase.phrase)).id == run_phrase.id
      end)

    {kept,
     Enum.map(variants, fn variant ->
       kept_phrase = Map.fetch!(kept_by_spelling, Spelling.without_diacritics(variant.phrase.phrase)).phrase.phrase
       %{phrase_id: variant.id, reason: Rejection.spelling_variant(kept_phrase)}
     end)}
  end

  defp split_close_variants(run_phrases, place) do
    variants =
      run_phrases
      |> Enum.with_index()
      |> Enum.flat_map(&close_variant_candidate(&1, place))
      |> Enum.group_by(& &1.key)
      |> Enum.flat_map(fn {_key, candidates} -> close_variants_of(candidates) end)

    variant_ids = MapSet.new(variants, & &1.phrase_id)
    {Enum.reject(run_phrases, &MapSet.member?(variant_ids, &1.id)), variants}
  end

  defp close_variant_candidate({run_phrase, index}, place) do
    case judged_figures(run_phrase, place) do
      %{volume: volume} = figures when is_integer(volume) and volume > 0 ->
        words = words_of(run_phrase.phrase.phrase)
        [%{run_phrase: run_phrase, index: index, words: words, key: candidate_key(figures, words)}]

      _no_searches ->
        []
    end
  end

  defp candidate_key(figures, %{long: [], short: short}), do: {Demand.figures_key(figures), :short_only, short}
  defp candidate_key(figures, %{long: long}), do: {Demand.figures_key(figures), MapSet.new(long)}

  defp close_variants_of([]), do: []

  defp close_variants_of(candidates) do
    kept = Enum.min_by(candidates, &{MapSet.size(&1.words.short), typing_order(&1)})

    {joined, rest} =
      candidates
      |> List.delete(kept)
      |> Enum.split_with(&MapSet.subset?(kept.words.short, &1.words.short))

    Enum.map(
      joined,
      &%{phrase_id: &1.run_phrase.id, kept_id: kept.run_phrase.id, kept_text: kept.run_phrase.phrase.phrase}
    ) ++
      close_variants_of(rest)
  end

  defp close_variant_rejections(close_variants, %{"niches" => niches, "rejected" => rejected}, beyond_limit_ids) do
    grouped_ids = niches |> Enum.flat_map(& &1["phrase_ids"]) |> MapSet.new()
    model_reasons = Map.new(rejected, &{&1["phrase_id"], &1["reason"]})

    Enum.flat_map(close_variants, fn %{phrase_id: phrase_id, kept_id: kept_id, kept_text: kept_text} ->
      cond do
        MapSet.member?(beyond_limit_ids, kept_id) ->
          [%{phrase_id: phrase_id, reason: Rejection.beyond_limit()}]

        MapSet.member?(grouped_ids, kept_id) ->
          [%{phrase_id: phrase_id, reason: Rejection.close_variant(kept_text)}]

        Map.has_key?(model_reasons, kept_id) ->
          [%{phrase_id: phrase_id, reason: Map.fetch!(model_reasons, kept_id)}]

        true ->
          []
      end
    end)
  end

  defp judged_figures(%{city_metrics: %{} = metrics}, :city), do: figures(metrics)
  defp judged_figures(%{metrics: %{} = metrics}, place) when place in [:country, :world], do: figures(metrics)
  defp judged_figures(_run_phrase, _place), do: nil

  defp figures(metrics), do: %{volume: metrics.search_volume, cpc: metrics.cpc, trend: metrics.trend}

  defp words_of(text) do
    {long, short} =
      text
      |> String.downcase()
      |> String.split(~r/[^\p{L}\p{M}\p{N}]+/u, trim: true)
      |> Enum.split_with(&counts_whole_or_long?/1)

    %{long: Enum.map(long, &stem/1), short: MapSet.new(short)}
  end

  defp counts_whole_or_long?(word), do: whole_word?(word) or String.length(word) > @joining_word_length

  defp stem(word) do
    if whole_word?(word), do: word, else: String.slice(word, 0, @stem_length)
  end

  defp whole_word?(word),
    do: Regex.match?(~r/[\p{N}\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}]/u, word)

  defp typing_order(%{run_phrase: run_phrase, index: index, words: %{long: long}}) do
    text = run_phrase.phrase.phrase
    repeated? = length(long) != length(Enum.uniq(long))

    {repeated?, text |> String.split() |> length(), String.length(text), index}
  end

  defp left_out_by_volumes(run) do
    case Research.step_output(run, @volumes_step_number) do
      {:ok, output} ->
        output
        |> Volumes.left_out_in_output()
        |> Enum.map(&%{phrase_id: &1["phrase_id"], reason: &1["reason"]})

      :error ->
        []
    end
  end

  defp rejected_unsent(phrases_beyond_limit, spelling_variants) do
    Enum.map(phrases_beyond_limit, &%{phrase_id: &1.id, reason: Rejection.beyond_limit()}) ++ spelling_variants
  end

  defp phrases_to_send([]), do: {:error, @no_phrases_error}

  defp phrases_to_send(run_phrases) do
    {:ok,
     Enum.map(run_phrases, fn run_phrase ->
       %{
         id: run_phrase.id,
         phrase: run_phrase.phrase.phrase,
         volume: run_phrase.metrics && run_phrase.metrics.search_volume
       }
     end)}
  end

  defp phrase_limit, do: Application.fetch_env!(:dirmoon, :grouping_phrase_limit)

  defp cleaned_grouping(%{input: %{phrases: phrases}} = request) do
    with {:ok, answer, cost} <- LLM.structured(request),
         {:ok, grouping} <- clean_answer(answer, MapSet.new(phrases, & &1.id)),
         do: {:ok, grouping, cost}
  end

  defp request(run, phrases) do
    %{
      task: :filter_and_group,
      system: @system,
      prompt: prompt(run, phrases),
      schema: @schema,
      input: %{phrases: phrases}
    }
  end

  defp prompt(run, phrases) do
    [
      "Business description:\n#{run.description}",
      mode_line(run),
      place_line(run),
      "The phrases are in #{run.language_name}, the language of the business's market.",
      @dropping_rules,
      @grouping_rules,
      "Each niche has a name, " <>
        "an intent and a reading in two sentences: what the people searching want and who answers them today. " <>
        "Every phrase goes into one niche or into the rejected ones.",
      "Write every niche name, intent, reading and rejection reason in English: the owner of this tool reads " <>
        "them in English, whatever the language of the phrases.",
      "The owner is a small-business owner, not a marketer. Write the names, intents, readings and reasons " <>
        "in plain words: what customers want and what they type into Google. Never use the words niche, " <>
        "phrase, keyword, seed, SERP, CPC, search volume, score or search intent in them. " <> @own_words_rule,
      @naming_rules,
      "Point to phrases only by the ids from the list.",
      "Phrases (id: phrase (monthly volume)):\n" <> Enum.map_join(phrases, "\n", &phrase_line/1)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
  end

  defp mode_line(%Run{mode: :existing_site, domain: domain}),
    do: "Mode: existing site, domain: #{HostName.to_unicode(domain)}."

  defp mode_line(%Run{mode: :new_idea}), do: "Mode: new idea, the business has no site yet."

  defp place_line(run) do
    cond do
      Run.whole_world?(run) -> "The business serves the whole world, no single country."
      run.city in [nil, ""] -> "The business serves #{run.country_name}."
      true -> "The business works in the city of #{run.city}, in #{run.country_name}."
    end
  end

  defp phrase_line(%{id: id, phrase: phrase, volume: nil}), do: "#{id}: #{phrase} (no data)"
  defp phrase_line(%{id: id, phrase: phrase, volume: volume}), do: "#{id}: #{phrase} (#{volume})"

  defp clean_answer(answer, sent_ids) do
    case clean_niches(answer, sent_ids) do
      %{niches: []} ->
        {:error, @no_niche_error}

      %{niches: niches, grouped_ids: grouped_ids} ->
        {:ok, %{"niches" => niches, "rejected" => clean_rejected(answer, MapSet.difference(sent_ids, grouped_ids))}}
    end
  end

  defp clean_niches(answer, sent_ids) do
    answer
    |> maps_at("niches")
    |> Enum.reduce(%{niches: [], grouped_ids: MapSet.new()}, fn niche, cleaned ->
      add_niche(cleaned, %{
        name: trimmed(niche["name"]),
        niche: niche,
        phrase_ids: ungrouped_sent_ids(niche["phrase_ids"], %{sent_ids: sent_ids, grouped_ids: cleaned.grouped_ids})
      })
    end)
    |> Map.update!(:niches, &Enum.reverse/1)
  end

  defp ungrouped_sent_ids(phrase_ids, %{sent_ids: sent_ids, grouped_ids: grouped_ids}) do
    phrase_ids
    |> List.wrap()
    |> Enum.filter(&(MapSet.member?(sent_ids, &1) and not MapSet.member?(grouped_ids, &1)))
    |> Enum.uniq()
  end

  defp add_niche(cleaned, %{name: nil}), do: cleaned
  defp add_niche(cleaned, %{phrase_ids: []}), do: cleaned

  defp add_niche(%{niches: niches, grouped_ids: grouped_ids}, %{name: name, niche: niche, phrase_ids: phrase_ids}) do
    %{
      niches: [cleaned_niche(niche, name, phrase_ids) | niches],
      grouped_ids: MapSet.union(grouped_ids, MapSet.new(phrase_ids))
    }
  end

  defp cleaned_niche(niche, name, phrase_ids) do
    %{
      "name" => capped_name(name),
      "intent" => trimmed(niche["intent"]),
      "reading" => trimmed(niche["reading"]),
      "phrase_ids" => phrase_ids
    }
  end

  defp capped_name(name) do
    name
    |> String.codepoints()
    |> Enum.take(Niche.max_name_length())
    |> Enum.join()
  end

  defp clean_rejected(answer, rejectable_ids) do
    answer
    |> maps_at("rejected")
    |> Enum.filter(&MapSet.member?(rejectable_ids, &1["phrase_id"]))
    |> Enum.uniq_by(& &1["phrase_id"])
    |> Enum.map(&%{"phrase_id" => &1["phrase_id"], "reason" => trimmed(&1["reason"]) || @default_rejection_reason})
  end

  defp maps_at(answer, key) do
    answer
    |> Map.get(key)
    |> List.wrap()
    |> Enum.filter(&is_map/1)
  end

  defp trimmed(text) when is_binary(text) do
    case String.trim(text) do
      "" -> nil
      trimmed_text -> trimmed_text
    end
  end

  defp trimmed(_not_text), do: nil

  defp grouping(%{"niches" => niches, "rejected" => rejected}, rejected_unsent) do
    %{
      niches:
        Enum.map(niches, fn niche ->
          %{name: niche["name"], intent: niche["intent"], reading: niche["reading"], phrase_ids: niche["phrase_ids"]}
        end),
      rejected: Enum.map(rejected, &%{phrase_id: &1["phrase_id"], reason: &1["reason"]}) ++ rejected_unsent
    }
  end

  defp output(%{niches: niches, kept: kept, rejected: rejected, left_out: left_out}) do
    %{"niches" => niches, "kept" => kept, "rejected" => rejected, "left_out" => left_out}
  end

  @doc """
  The line of a finished Step 4, worked out from what the run holds now:
  its number of Niches and of Phrases read and left out
  (`Phrases.count_kept_and_left_out/1`), so a run stored before the
  left-out count changed reads the same as a new one.
  """
  def done_line(%Run{} = run) do
    result_line(%{niches: Niches.count_for_run(run), left_out: Phrases.count_kept_and_left_out(run).left_out})
  end

  defp result_line(%{niches: niches, left_out: 0}), do: "Found #{Format.integer(niches)}"

  defp result_line(%{niches: niches, left_out: left_out}) do
    "Found #{Format.integer(niches)}, left out #{Format.integer(left_out)} #{Format.plural(left_out, @left_out_forms)}"
  end
end
