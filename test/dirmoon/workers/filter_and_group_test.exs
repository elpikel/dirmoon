defmodule Dirmoon.Workers.FilterAndGroupTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Mox

  alias Dirmoon.Niches.Niche
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.Workers.CheckCompetition
  alias Dirmoon.Workers.FilterAndGroup
  alias Dirmoon.Workers.MatchSitePages

  test "the model's groups are stored as niches with their name, intent, reading and phrases" do
    run = insert(:run, steps: build_run_steps())
    hotel = phrase_in_run(run, "hotel dla psów", 300)
    boarding = phrase_in_run(run, "hotel dla psa cena", 200)
    grooming = phrase_in_run(run, "strzyżenie psów", 100)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{task: :filter_and_group} ->
      answer(%{
        "niches" => [
          niche_answer("Hotel dla psa", [hotel.id, boarding.id]),
          niche_answer("Strzyżenie psów", [grooming.id])
        ],
        "rejected" => []
      })
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [first_niche, second_niche] =
             Niche
             |> from(as: :niche)
             |> where([niche: niche], niche.run_id == ^run.id)
             |> order_by([niche: niche], asc: niche.position)
             |> Repo.all()

    assert %Niche{
             name: "Hotel dla psa",
             intent: "transakcyjna",
             reading: "Ludzie szukają tej usługi. Odpowiadają im katalogi.",
             status: :proposed
           } = first_niche

    assert %Niche{name: "Strzyżenie psów"} = second_niche

    assert cluster_ids(run) == %{
             hotel.id => first_niche.id,
             boarding.id => first_niche.id,
             grooming.id => second_niche.id
           }
  end

  test "the step is done with the counts of niches and rejected phrases" do
    run = insert(:run, steps: build_run_steps())
    [first, second, third, fourth] = Enum.map(1..4, &phrase_in_run(run, "fraza #{&1}", 10 * &1))

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Nisza A", [first.id]), niche_answer("Nisza B", [second.id])],
        "rejected" => [%{"phrase_id" => third.id, "reason" => "inna branża"}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunStep{status: :done, result: "Found 2, left out 2 searches", output: output} =
             step(run, 4)

    assert output == %{"niches" => 2, "kept" => 2, "rejected" => 2, "left_out" => 2}
    assert Repo.get!(RunPhrase, fourth.id).status == :rejected
  end

  test "phrases the model drops as outside the business are rejected with its reason" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    dropped = phrase_in_run(run, "hotel w zakopanem", 900)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Hotel dla psa", [kept.id])],
        "rejected" => [%{"phrase_id" => dropped.id, "reason" => "  hotel dla ludzi, nie dla psów "}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunPhrase{status: :rejected, rejection_reason: "hotel dla ludzi, nie dla psów", cluster_id: nil} =
             Repo.get!(RunPhrase, dropped.id)

    assert %RunPhrase{status: :kept, rejection_reason: nil} = Repo.get!(RunPhrase, kept.id)
  end

  test "a phrase id the run doesn't have is ignored" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    unknown_id = kept.id + 1_000_000

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Hotel dla psa", [unknown_id, kept.id]), niche_answer("Wymyślona", [unknown_id])],
        "rejected" => [%{"phrase_id" => unknown_id, "reason" => "inna branża"}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%Niche{id: niche_id, name: "Hotel dla psa"}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert cluster_ids(run) == %{kept.id => niche_id}
    assert %RunStep{output: %{"niches" => 1, "kept" => 1, "rejected" => 0}} = step(run, 4)
  end

  test "a phrase id belonging to another run is ignored and that run's phrase is left as it was" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    other_run_phrase = phrase_in_run(insert(:run), "hotel dla kota", 500)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Hotel dla psa", [kept.id, other_run_phrase.id])],
        "rejected" => [%{"phrase_id" => other_run_phrase.id, "reason" => "inna branża"}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunPhrase{status: :kept, rejection_reason: nil, cluster_id: nil} =
             Repo.get!(RunPhrase, other_run_phrase.id)

    assert [%Niche{id: niche_id}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert cluster_ids(run) == %{kept.id => niche_id}
  end

  test "phrases the model leaves out are rejected as skipped by the model" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    left_out = phrase_in_run(run, "psi hotel opinie", 40)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model", cluster_id: nil} =
             Repo.get!(RunPhrase, left_out.id)
  end

  test "spellings of one phrase that differ only in Polish letters are sent once, as the spelling with the most of them" do
    run = insert(:run, steps: build_run_steps())
    plain = spelling_in_run(run, "wypozyczalnia lyzew spellingtest", 260)
    half = spelling_in_run(run, "wypozyczalnia łyżew spellingtest", 260)
    full = spelling_in_run(run, "Wypożyczalnia łyżew spellingtest", 260)
    other = spelling_in_run(run, "wypożyczenie łyżew spellingtest", 250)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:sent, Enum.map(request.input.phrases, & &1.id)})
      answer(%{"niches" => [niche_answer("Wypożyczanie łyżew", [full.id, other.id, plain.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:sent, sent_ids}
    assert Enum.sort(sent_ids) == Enum.sort([full.id, other.id])
    assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, full.id)
    assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, other.id)

    for variant <- [plain, half] do
      assert %RunPhrase{
               status: :rejected,
               rejection_reason: "another spelling of “wypożyczalnia łyżew spellingtest”",
               cluster_id: nil
             } = Repo.get!(RunPhrase, variant.id)
    end

    assert %RunStep{status: :done, result: "Found 1", output: %{"rejected" => 2}} = step(run, 4)
  end

  test "of two spellings with as many Polish letters one stays and the other is rejected as its variant" do
    run = insert(:run, steps: build_run_steps())
    first = spelling_in_run(run, "łyzwy gdansk spellingtest", 90)
    second = spelling_in_run(run, "lyzwy gdańsk spellingtest", 90)

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      answer(%{"niches" => [niche_answer("Łyżwy", Enum.map(request.input.phrases, & &1.id))], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%RunPhrase{status: :kept} = kept, %RunPhrase{status: :rejected} = rejected] =
             [first.id, second.id]
             |> Enum.map(&(RunPhrase |> Repo.get!(&1) |> Repo.preload(:phrase)))
             |> Enum.sort_by(& &1.status)

    assert rejected.rejection_reason == "another spelling of “#{kept.phrase.phrase}”"
  end

  test "a phrase named in several niches stays in the first, and a niche left empty is dropped" do
    run = insert(:run, steps: build_run_steps())
    shared = phrase_in_run(run, "hotel dla psów", 300)
    other = phrase_in_run(run, "strzyżenie psów", 100)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [
          niche_answer("Hotel dla psa", [shared.id, shared.id]),
          niche_answer("Duplikat", [shared.id]),
          niche_answer("Strzyżenie", [other.id])
        ],
        "rejected" => [%{"phrase_id" => shared.id, "reason" => "inna branża"}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [
             %Niche{id: first_id, name: "Hotel dla psa", position: 1},
             %Niche{id: second_id, name: "Strzyżenie", position: 2}
           ] =
             Niche
             |> from(as: :niche)
             |> where([niche: niche], niche.run_id == ^run.id)
             |> order_by([niche: niche], asc: niche.position)
             |> Repo.all()

    assert cluster_ids(run) == %{shared.id => first_id, other.id => second_id}
    assert Repo.get!(RunPhrase, shared.id).status == :kept
  end

  test "niche names and readings are trimmed and a niche without a name is dropped" do
    run = insert(:run, steps: build_run_steps())
    named = phrase_in_run(run, "hotel dla psów", 300)
    nameless = phrase_in_run(run, "strzyżenie psów", 100)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [
          %{
            "name" => "  Hotel dla psa ",
            "intent" => " lokalna ",
            "reading" => " Zdanie pierwsze. Zdanie drugie. ",
            "phrase_ids" => [named.id]
          },
          %{"name" => "   ", "intent" => "lokalna", "reading" => "Bez nazwy.", "phrase_ids" => [nameless.id]}
        ],
        "rejected" => []
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%Niche{name: "Hotel dla psa", intent: "lokalna", reading: "Zdanie pierwsze. Zdanie drugie."}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model"} = Repo.get!(RunPhrase, nameless.id)
  end

  test "a niche name longer than the column allows is cut to the maximum length and stored" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    long_name = String.duplicate("ż", Niche.max_name_length() + 40)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer(long_name, [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%Niche{name: name}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert name == String.duplicate("ż", Niche.max_name_length())
    assert %RunStep{status: :done} = step(run, 4)
  end

  test "the request lists the run's phrases by id with their country volumes and nothing from other runs" do
    run = insert(:run, steps: build_run_steps())
    with_volume = phrase_in_run(run, "hotel dla psów", 300)
    without_volume = run_phrase_without_volume(run, "psi hotel nocleg")
    other_run_phrase = phrase_in_run(insert(:run), "hotel dla kota", 500)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [with_volume.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{task: :filter_and_group, prompt: prompt, input: %{phrases: phrases}}}

    assert phrases == [
             %{id: with_volume.id, phrase: with_volume.phrase.phrase, volume: 300},
             %{id: without_volume.id, phrase: without_volume.phrase.phrase, volume: nil}
           ]

    assert prompt =~ "#{with_volume.id}: #{with_volume.phrase.phrase} (300)"
    assert prompt =~ "#{without_volume.id}: #{without_volume.phrase.phrase} (no data)"
    refute prompt =~ other_run_phrase.phrase.phrase
    refute Enum.any?(phrases, &(&1.id == other_run_phrase.id))
  end

  test "the prompt describes the business so the model can drop phrases outside it" do
    run =
      insert(:run,
        description: "Hotel dla psów pod miastem",
        city: "Gdańsk",
        steps: build_run_steps()
      )

    kept = phrase_in_run(run, "hotel dla psów", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, system: system}}
    assert prompt =~ "Hotel dla psów pod miastem"
    assert prompt =~ "Gdańsk"
    assert prompt =~ "new idea"
    assert system =~ "ids"
  end

  test "the prompt names the phrases' market language and asks for what the owner reads in English" do
    run = insert(:run, language_code: "pl", steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, system: system}}
    assert prompt =~ "The phrases are in Polish"
    assert prompt =~ "Write every niche name, intent, reading and rejection reason in English"
    assert system =~ "in English"
  end

  test "the prompt asks for what the owner reads in plain words, without marketing jargon" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "The owner is a small-business owner, not a marketer."
    assert prompt =~ "in plain words: what customers want and what they type into Google."

    assert prompt =~
             "Never use the words niche, phrase, keyword, seed, SERP, CPC, search volume, score or search intent in them."
  end

  test "the prompt asks for topic names that say what people look for in the business's own words" do
    run = insert(:run, description: "Naprawa rowerów u klienta", city: "Gdańsk", steps: build_run_steps())
    kept = phrase_in_run(run, "mobilny serwis rowerowy gdańsk cennik", 30)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Prices for mobile bike repair in Gdańsk", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "Name each niche so a small-business owner understands the name without opening the niche."

    assert prompt =~
             "The name says what the people searching are looking for, in plain English, and names the thing itself " <>
               "in the words the business description uses for it, not in words of your own."

    assert prompt =~
             "Never use an idiom, a metaphor or a shorthand the description doesn't use, a marketing word, " <>
               ~s{or a label that leaves the thing out (such as "Prices" or "Local offers").}

    assert prompt =~ "When a niche is about a named place, the name includes it."
    assert prompt =~ "The business works in the city of Gdańsk, in Poland."

    assert prompt =~
             "When two niches differ by a place, or by a detail that earned a niche of its own, their names show that difference: " <>
               "the general niche gets the plain name of the thing, and only the niche about a named place adds the place."

    assert prompt =~ "A name never says what it lacks and never carries a note in brackets."

    assert prompt =~
             "Never call what you make a topic, group, theme, segment, category or cluster, " <>
               "and never say you sorted or grouped anything; use such a word only when it is the thing " <>
               "the customers themselves search for (say, people looking for blog topics)."

    assert prompt =~ ~s("Leeds" and "Nearby" → "Wedding cakes in Leeds" and "Wedding cakes to order")
    refute prompt =~ "no city named"

    assert prompt =~
             "Write the name in sentence case, without a full stop at the end, as short as it can be while it still names the thing."

    assert prompt =~ ~s("Big-day bakes" → "Wedding cakes to order")
    assert prompt =~ ~s("Prices" → "Wedding cake prices in Leeds")
    refute prompt =~ "bike"
    assert prompt =~ "Every phrase goes into one niche or into the rejected ones."
    assert prompt =~ "Point to phrases only by the ids from the list."
  end

  test "the prompt asks for few, broad topics, with details kept with the general searches and the volumes used" do
    run = insert(:run, description: "Palarnia kawy z subskrypcją", steps: build_run_steps())
    kept = phrase_in_run(run, "kawa ziarnista", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Coffee beans", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt, system: system}}
    assert system =~ "group the rest into as few niches as they need"
    assert prompt =~ "Make as few niches as the phrases need."
    assert prompt =~ "A niche is one thing customers want that the business could answer with one page."
    assert prompt =~ "Each phrase's monthly volume is in brackets: use it"

    assert prompt =~
             "A phrase that differs from the general phrases for a thing only by a detail goes into the same niche as them: " <>
               "an amount or size, a price word (cheap, affordable), a ranking word (best, top), " <>
               "a use (for a birthday, as a gift) or a quality word (handmade, luxury)."

    assert prompt =~
             "A detail gets a niche of its own only when its phrases together are typed about a quarter as often as the whole niche or more."

    assert prompt =~ "A phrase that names the country or the whole area the business serves counts as naming no place."

    assert prompt =~
             "Never make a niche for one or two rarely typed phrases, not even for a named place: put them in the closest niche."

    assert prompt =~
             "A separate niche is for a different thing wanted: a different product or service, " <>
               "buying rather than learning how to do it, or a named place whose phrases are typed often enough by the rule above."

    assert prompt =~ "The business serves Poland."

    assert prompt =~
             ~s("wedding cake", "cheap wedding cake", "3 tier wedding cake" and "wedding cake for 50 guests" are one niche)

    refute prompt =~ ~r/coffee|kawa ziarnista \(/i
  end

  test "the prompt drops only searches the business can't answer, never over a detail, with a handful of shared reasons" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "kawa ziarnista", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Coffee beans", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}

    assert prompt =~
             "Drop a phrase only when it asks for a different product or service than the business offers, " <>
               "names another business, or names another country or city than the one the business serves."

    assert prompt =~
             "Never drop a phrase over a size, an amount, how often, a delivery day or a price, " <>
               "even when the description names a different one: it goes into the niche for that thing."

    assert prompt =~
             "Use the same reason sentence for every phrase dropped for the same cause, and keep to a handful of different reasons."

    assert prompt =~ ~s(every phrase naming another bakery gets "Looks for another bakery by name")
  end

  test "the prompt of a whole-world run says the business serves the whole world" do
    run = insert(:whole_world_run, steps: build_run_steps())
    kept = run_phrase_without_volume(run, "coffee beans")
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Coffee beans", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "The business serves the whole world, no single country."
  end

  test "the prompt of an existing site names its domain" do
    run = insert(:run, mode: :existing_site, domain: "hotel-testowy.example", steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "Mode: existing site, domain: hotel-testowy.example."
  end

  test "the prompt names an international domain in its Unicode form" do
    run = insert(:run, mode: :existing_site, domain: "xn--w-uga1v8h.pl", steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:llm_request, request})
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:llm_request, %{prompt: prompt}}
    assert prompt =~ "Mode: existing site, domain: żółw.pl."
  end

  test "a niche name or rejection reason that is not text counts as missing" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    numbered = phrase_in_run(run, "hotel dla kotów", 200)
    dropped = phrase_in_run(run, "hotel w górach", 100)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [
          niche_answer("Hotel dla psa", [kept.id]),
          %{"name" => 42, "intent" => 7, "reading" => nil, "phrase_ids" => [numbered.id]}
        ],
        "rejected" => [%{"phrase_id" => dropped.id, "reason" => ["poza ofertą"]}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%Niche{name: "Hotel dla psa"}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model"} = Repo.get!(RunPhrase, numbered.id)

    assert %RunPhrase{status: :rejected, rejection_reason: "the AI left it out without a reason"} =
             Repo.get!(RunPhrase, dropped.id)
  end

  test "the competition step is enqueued after the phrases are grouped" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done}))
    kept = phrase_in_run(run, "hotel dla psów", 300)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_enqueued(worker: CheckCompetition, args: %{run_id: run.id})
  end

  test "when an existing site's phrases are grouped the matching of its pages to the Niches is enqueued" do
    run = insert(:run, mode: :existing_site, domain: "hotel-testowy.example", steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_enqueued(worker: MatchSitePages, args: %{run_id: run.id})
  end

  test "a new idea's grouped phrases enqueue no matching of pages" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    refute_enqueued(worker: MatchSitePages)
  end

  @tag :capture_log
  test "an existing site's grouping that fails its attempt enqueues no matching of pages" do
    run = insert(:run, mode: :existing_site, domain: "hotel-testowy.example", steps: build_run_steps())
    phrase_in_run(run, "hotel dla psów", 300)
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> {:error, :timeout} end)

    assert {:error, _reason} = perform_job(FilterAndGroup, %{run_id: run.id}, attempt: 1)

    refute_enqueued(worker: MatchSitePages)
  end

  test "re-running the step after a reset reuses the stored answer and doesn't duplicate niches" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)
    dropped = phrase_in_run(run, "hotel w zakopanem", 900)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Hotel dla psa", [kept.id])],
        "rejected" => [%{"phrase_id" => dropped.id, "reason" => "inna branża"}]
      })
    end)

    :ok = perform_job(FilterAndGroup, %{run_id: run.id})
    run |> step(4) |> RunStep.reset_changeset() |> Repo.update!()

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert [%Niche{id: niche_id}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert cluster_ids(run) == %{kept.id => niche_id}
    assert %RunPhrase{status: :rejected, rejection_reason: "inna branża"} = Repo.get!(RunPhrase, dropped.id)
    assert %RunStep{status: :done, result: "Found 1, left out 1 search"} = step(run, 4)
    assert [%ApiRequest{service: "llm", operation: "filter_and_group"}] = Repo.all(ApiRequest)
  end

  @tag :capture_log
  test "an answer with no valid niche is not recorded and the retry asks the model again" do
    run = insert(:run, steps: build_run_steps())
    kept = phrase_in_run(run, "hotel dla psów", 300)

    Dirmoon.LLMMock
    |> expect(:structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Pusta", [kept.id + 1_000_000])], "rejected" => []})
    end)
    |> expect(:structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Hotel dla psa", [kept.id])], "rejected" => []})
    end)

    assert {:error, "I couldn't put the searches together this time. Resume and I'll try again."} =
             perform_job(FilterAndGroup, %{run_id: run.id}, attempt: 1)

    assert Repo.all(ApiRequest) == []
    assert Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all() == []

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id}, attempt: 2)

    assert [%Niche{name: "Hotel dla psa"}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert [%ApiRequest{operation: "filter_and_group"}] = Repo.all(ApiRequest)
  end

  @tag :capture_log
  test "a run without phrases fails the step on the last attempt without asking the model" do
    run = insert(:run, steps: build_run_steps())
    expect(Dirmoon.LLMMock, :structured, 0, fn _request -> answer(%{}) end)

    assert {:cancel,
            "None of the searches I found could be counted, so there is nothing to put together. Resuming won't change that: start a new research and describe the business in other words."} =
             perform_job(FilterAndGroup, %{run_id: run.id}, attempt: 3)

    assert %RunStep{
             status: :failed,
             error:
               "None of the searches I found could be counted, so there is nothing to put together. Resuming won't change that: start a new research and describe the business in other words."
           } = step(run, 4)

    assert %Run{status: :failed} = Repo.get!(Run, run.id)
  end

  @tag :capture_log
  test "without an LLM provider the step and the run fail with a readable reason" do
    run = insert(:run, steps: build_run_steps())
    phrase_in_run(run, "hotel dla psów", 300)
    expect(Dirmoon.LLMMock, :structured, 1, fn _request -> {:error, :llm_not_configured} end)

    assert {:cancel, :llm_not_configured} = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunStep{status: :failed, error: "No OpenAI API key"} = step(run, 4)
    assert %Run{status: :failed} = Repo.get!(Run, run.id)
    assert Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all() == []
    assert all_enqueued() == []
  end

  test "a Step 4 job is stopped after 10 minutes, twice its one LLM request at most" do
    assert FilterAndGroup.timeout(%Oban.Job{}) == to_timeout(minute: 10)
  end

  test "searches Step 3 left out because Google can't count them are not sent and stay left out with Step 3's reason" do
    reason = "Google can't count searches with a symbol like ™"
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done}))
    kept = phrase_in_run(run, "kawa ziarnista", 300)
    left_out = phrase_in_run(run, "starbucks reserve", 200)
    left_out |> Ecto.Changeset.change(status: :rejected, rejection_reason: reason) |> Repo.update!()

    run
    |> step(3)
    |> Ecto.Changeset.change(output: %{"left_out" => [%{"phrase_id" => left_out.id, "reason" => reason}]})
    |> Repo.update!()

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.map(phrases, & &1.id) == [kept.id]
      answer(%{"niches" => [niche_answer("Kawa", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunPhrase{status: :rejected, rejection_reason: ^reason, cluster_id: nil} = Repo.get!(RunPhrase, left_out.id)
    assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, kept.id)
  end

  test "a Step 3 output from before searches were left out there leaves out nothing" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done}, %{3 => %{"country" => %{}}}))
    phrase = phrase_in_run(run, "kawa ziarnista", 300)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: [sent]}} ->
      assert sent.id == phrase.id
      answer(%{"niches" => [niche_answer("Kawa", [phrase.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "before it asks the model, the step stores how many searches it sends" do
    run = insert(:run, steps: build_run_steps())
    phrases = Enum.map(1..3, &phrase_in_run(run, "fraza #{&1}", 10 * &1))

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      assert %RunStep{progress: %{"total" => 3} = progress} = step(run, 4)
      refute Map.has_key?(progress, "done")
      answer(%{"niches" => [niche_answer("Frazy", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "Google's close variants of one search are sent once, the rest left out naming the kept one" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 480, trend: trend_of([400, 480])}
    repeated = exact_in_run(run, "quillfern kettles quillfern", figures)
    reordered = exact_in_run(run, "kettles quillfern", figures)
    kept = exact_in_run(run, "quillfern kettle", figures)
    joined = exact_in_run(run, "quillfern and kettles", figures)
    test_process = self()

    expect(Dirmoon.LLMMock, :structured, 1, fn request ->
      send(test_process, {:sent, Enum.map(request.input.phrases, & &1.id)})
      answer(%{"niches" => [niche_answer("Quillfern kettles", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert_received {:sent, [sent_id]}
    assert sent_id == kept.id
    assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, kept.id)

    for variant <- [repeated, reordered, joined] do
      assert %RunPhrase{
               status: :rejected,
               rejection_reason: "Google counts this as the same search as “quillfern kettle”",
               cluster_id: nil
             } = Repo.get!(RunPhrase, variant.id)
    end

    assert %RunStep{result: "Found 1", output: %{"rejected" => 3, "left_out" => 0}} = step(run, 4)
  end

  test "of close variants the one with fewest short words, then without a repeated word, stays" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 210, trend: trend_of([200, 210])}
    exact_in_run(run, "corri lamps lampsy", figures)
    exact_in_run(run, "lamps for corrimal", figures)
    kept = exact_in_run(run, "lamps corrimal", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: [sent]}} ->
      assert sent.id == kept.id
      answer(%{"niches" => [niche_answer("Lamps", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "of close variants the one with fewest words stays, then the shortest, even if later in the list" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 190, trend: trend_of([180, 190])}
    exact_in_run(run, "brindlewick lamps for you", figures)
    exact_in_run(run, "brindlewick lampsy", figures)
    kept = exact_in_run(run, "lamps brindlewick", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: [sent]}} ->
      assert sent.id == kept.id
      answer(%{"niches" => [niche_answer("Lamps", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "close variants with equally plausible texts keep the earlier one in the list" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 70, trend: trend_of([60, 70])}
    first = exact_in_run(run, "corvalis mugs", figures)
    second = exact_in_run(run, "mugs corvalis", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: [sent]}} ->
      assert sent.id == first.id
      answer(%{"niches" => [niche_answer("Mugs", [first.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
    assert %RunPhrase{status: :rejected} = Repo.get!(RunPhrase, second.id)
  end

  test "unrelated searches with the same figures, and the same words with other figures, are all sent" do
    run = insert(:run, steps: build_run_steps())
    flat = %{search_volume: 10, trend: trend_of([10, 10])}
    exact_in_run(run, "buy fresh tamberine beans", flat)
    exact_in_run(run, "tamberine roaster brand", flat)
    exact_in_run(run, "tamberine teapots", %{search_volume: 90, trend: trend_of([80, 90])})
    exact_in_run(run, "teapots tamberine", %{search_volume: 40, trend: trend_of([30, 40])})
    exact_in_run(run, "tamberine cups", %{search_volume: 50, trend: trend_of([50, 50]), cpc: Decimal.new("1.10")})
    exact_in_run(run, "cups tamberine", %{search_volume: 50, trend: trend_of([50, 50]), cpc: Decimal.new("1.20")})
    exact_in_run(run, "tamberine bowls more", flat)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.count(phrases) == 7
      answer(%{"niches" => [niche_answer("Tamberine", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "searches with no Volume, or with only short words, are never taken for one another" do
    run = insert(:run, steps: build_run_steps())
    without_volume = Enum.map(["zinnober jars", "jars zinnober"], &exact_in_run(run, &1, %{search_volume: nil}))
    without_metrics = Enum.map(["zinnober lids", "lids zinnober"], &insert_exact_run_phrase(run, &1))
    short_words = Enum.map(["spa", "the spa"], &exact_in_run(run, &1, %{search_volume: 30}))

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.count(phrases) == 6
      answer(%{"niches" => [niche_answer("Zinnober", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    for run_phrase <- without_volume ++ without_metrics ++ short_words do
      assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, run_phrase.id)
    end
  end

  test "a city run compares its searches' figures in the city it is judged on" do
    run = insert(:run, city: "Gdańsk", city_location_code: 9_990_777, steps: build_run_steps())
    kept = exact_in_run(run, "sylvarin bikes", %{search_volume: 300})
    variant = exact_in_run(run, "bikes sylvarin", %{search_volume: 200})

    for run_phrase <- [kept, variant] do
      insert(:metrics, phrase: run_phrase.phrase, location_code: 9_990_777, search_volume: 40, trend: [])
    end

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: [sent]}} ->
      assert sent.id == kept.id
      answer(%{"niches" => [niche_answer("Bikes", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
    assert %RunPhrase{status: :rejected} = Repo.get!(RunPhrase, variant.id)
  end

  test "a run judged on its city doesn't merge searches it has no city figures for" do
    run = insert(:run, city: "Gdańsk", city_location_code: 9_990_778, steps: build_run_steps())
    judged = exact_in_run(run, "morvanite tools", %{search_volume: 300})
    insert(:metrics, phrase: judged.phrase, location_code: 9_990_778, search_volume: 40, trend: [])
    exact_in_run(run, "orbelline pots", %{search_volume: 80})
    exact_in_run(run, "pots orbelline", %{search_volume: 80})

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.count(phrases) == 3
      answer(%{"niches" => [niche_answer("Tools", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "a re-run with close variants sends the same request and reuses the recorded answer" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 150, trend: trend_of([140, 150])}
    kept = exact_in_run(run, "candles vellumbrook", figures)
    exact_in_run(run, "vellumbrook candles", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Candles", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    run |> step(4) |> RunStep.reset_changeset() |> Repo.update!()

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
    assert Repo.aggregate(from(api_request in ApiRequest, where: api_request.run_id == ^run.id), :count) == 1
  end

  test "a Niche's Demand is the same with its close variants left out, and Step 5 reads only the kept one" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 640, trend: trend_of([600, 640])}
    kept = exact_in_run(run, "ashgrove teas", figures)
    exact_in_run(run, "teas ashgrove", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{"niches" => [niche_answer("Teas", [kept.id])], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %{by_niche: by_niche} = Dirmoon.Phrases.market_totals(run)
    assert [%{demand: 640, keyword_ids: [keyword_id]}] = Map.values(by_niche)
    assert keyword_id == kept.keyword_id
    assert [%{id: ^keyword_id}] = Dirmoon.Phrases.top_kept_in_niches(run, 30)
  end

  test "searches that differ by a number, a short word or a word in a script without spaces are never merged" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 30, trend: trend_of([30, 30])}

    texts = [
      "pokój 2 osobowy",
      "pokój 3 osobowy",
      "gym near me",
      "spa near me",
      "car hire london",
      "van hire london",
      "ラーメン 新宿",
      "ラーメン 渋谷",
      "東京ラーメン屋",
      "東京ラーメン店"
    ]

    run_phrases = Enum.map(texts, &exact_in_run(run, &1, figures))

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.count(phrases) == 10
      answer(%{"niches" => [niche_answer("All", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    for run_phrase <- run_phrases do
      assert %RunPhrase{status: :kept} = Repo.get!(RunPhrase, run_phrase.id)
    end
  end

  test "searches typed 0 times a month are never merged" do
    run = insert(:run, steps: build_run_steps())
    run_phrases = Enum.map(["quorrel boots", "boots quorrel"], &exact_in_run(run, &1, %{search_volume: 0}))

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert Enum.count(phrases) == 2
      answer(%{"niches" => [niche_answer("Boots", Enum.map(run_phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
  end

  test "a variant with extra short words joins the search without them, but not one with other short words" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 320, trend: trend_of([300, 320])}
    kept = exact_in_run(run, "brewfold roastery", figures)
    joined = Enum.map(["a brewfold roaster", "brewfold and roaster"], &exact_in_run(run, &1, figures))
    hire = exact_in_run(run, "car hire brewfold", figures)
    other_hire = exact_in_run(run, "van hire brewfold", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert phrases |> Enum.map(& &1.id) |> Enum.sort() == Enum.sort([kept.id, hire.id, other_hire.id])
      answer(%{"niches" => [niche_answer("Brewfold", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    for variant <- joined do
      assert %RunPhrase{
               status: :rejected,
               rejection_reason: "Google counts this as the same search as “brewfold roastery”"
             } =
               Repo.get!(RunPhrase, variant.id)
    end
  end

  test "searches of short words only merge only when they have exactly the same words" do
    run = insert(:run, steps: build_run_steps())
    figures = %{search_volume: 60, trend: trend_of([60, 60])}
    kept = exact_in_run(run, "spa the yak", figures)
    same_words = exact_in_run(run, "the yak spa", figures)
    fewer_words = exact_in_run(run, "yak spa", figures)

    expect(Dirmoon.LLMMock, :structured, 1, fn %{input: %{phrases: phrases}} ->
      assert phrases |> Enum.map(& &1.id) |> Enum.sort() == Enum.sort([kept.id, fewer_words.id])
      answer(%{"niches" => [niche_answer("Yak spa", Enum.map(phrases, & &1.id))], "rejected" => []})
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})
    assert %RunPhrase{status: :rejected} = Repo.get!(RunPhrase, same_words.id)
  end

  test "a close variant whose kept search the model leaves out takes the model's reason, or is left out the same way" do
    run = insert(:run, steps: build_run_steps())
    rejected_figures = %{search_volume: 90, trend: trend_of([90, 90])}
    rejected_kept = exact_in_run(run, "kites pellowind", rejected_figures)
    rejected_variant = exact_in_run(run, "pellowind kites", rejected_figures)
    omitted_figures = %{search_volume: 80, trend: trend_of([80, 80])}
    omitted_kept = exact_in_run(run, "gliders pellowind", omitted_figures)
    omitted_variant = exact_in_run(run, "pellowind gliders", omitted_figures)
    grouped = exact_in_run(run, "pellowind shop", %{search_volume: 500})

    expect(Dirmoon.LLMMock, :structured, 1, fn _request ->
      answer(%{
        "niches" => [niche_answer("Pellowind", [grouped.id])],
        "rejected" => [%{"phrase_id" => rejected_kept.id, "reason" => "not about the business"}]
      })
    end)

    assert :ok = perform_job(FilterAndGroup, %{run_id: run.id})

    assert %RunPhrase{status: :rejected, rejection_reason: "not about the business"} =
             Repo.get!(RunPhrase, rejected_variant.id)

    %RunPhrase{rejection_reason: omitted_reason} = Repo.get!(RunPhrase, omitted_kept.id)

    assert %RunPhrase{status: :rejected, rejection_reason: ^omitted_reason} = Repo.get!(RunPhrase, omitted_variant.id)
    refute omitted_reason =~ "same search"
  end

  defp exact_in_run(run, text, figures) do
    phrase = insert(:phrase, phrase: text)

    insert(
      :metrics,
      Map.merge(%{phrase: phrase, location_code: run.location_code, cpc: Decimal.new("0.80"), trend: []}, figures)
    )

    insert(:run_phrase, run: run, phrase: phrase)
  end

  defp insert_exact_run_phrase(run, text), do: insert(:run_phrase, run: run, phrase: build(:phrase, phrase: text))

  defp trend_of(volumes) do
    volumes
    |> Enum.with_index(1)
    |> Enum.map(fn {volume, month} -> %{"year" => 2026, "month" => month, "search_volume" => volume} end)
  end

  defp phrase_in_run(run, text, search_volume) do
    phrase = insert(:phrase, phrase: unique_phrase_text(text))
    insert(:metrics, phrase: phrase, location_code: run.location_code, search_volume: search_volume)
    insert(:run_phrase, run: run, phrase: phrase)
  end

  defp spelling_in_run(run, text, search_volume) do
    phrase = insert(:phrase, phrase: String.downcase(text))
    insert(:metrics, phrase: phrase, location_code: run.location_code, search_volume: search_volume)
    insert(:run_phrase, run: run, phrase: phrase)
  end

  defp run_phrase_without_volume(run, text) do
    insert(:run_phrase, run: run, phrase: build(:phrase, phrase: unique_phrase_text(text)))
  end

  defp niche_answer(name, phrase_ids) do
    %{
      "name" => name,
      "intent" => "transakcyjna",
      "reading" => "Ludzie szukają tej usługi. Odpowiadają im katalogi.",
      "phrase_ids" => phrase_ids
    }
  end

  defp answer(body), do: {:ok, body, Decimal.new("0.004")}

  defp cluster_ids(run) do
    RunPhrase
    |> from(as: :run_phrase)
    |> where([run_phrase: run_phrase], run_phrase.run_id == ^run.id and not is_nil(run_phrase.cluster_id))
    |> select([run_phrase: run_phrase], {run_phrase.id, run_phrase.cluster_id})
    |> Repo.all()
    |> Map.new()
  end

  defp step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)
end
