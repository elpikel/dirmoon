defmodule Dirmoon.NichesTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Billing
  alias Dirmoon.Niches
  alias Dirmoon.Niches.Niche
  alias Dirmoon.Pages
  alias Dirmoon.Pages.Page
  alias Dirmoon.Phrases
  alias Dirmoon.Phrases.RunPhrase
  alias Dirmoon.Research
  alias Dirmoon.Research.Run
  alias Dirmoon.Workers.WriteBrief

  test "storing a grouping creates the niches in order, assigns their phrases and rejects the rest" do
    run = insert(:run)
    [grouped, dropped, left_out] = insert_list(3, :run_phrase, run: run)

    assert {:ok, %{niches: 1, kept: 1, rejected: 2}} =
             Niches.store_grouping(run, %{
               niches: [%{name: "Hotel dla psa", intent: "lokalna", reading: "Zdanie. Zdanie.", phrase_ids: [grouped.id]}],
               rejected: [%{phrase_id: dropped.id, reason: "inna branża"}]
             })

    assert [%Niche{id: niche_id, name: "Hotel dla psa", position: 1, status: :proposed}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert %RunPhrase{status: :kept, cluster_id: ^niche_id} = Repo.get!(RunPhrase, grouped.id)
    assert %RunPhrase{status: :rejected, rejection_reason: "inna branża"} = Repo.get!(RunPhrase, dropped.id)
    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model"} = Repo.get!(RunPhrase, left_out.id)
  end

  test "storing a grouping again replaces the run's niches and decisions instead of adding to them" do
    run = insert(:run)
    [first, second] = insert_list(2, :run_phrase, run: run)

    {:ok, _counts} =
      Niches.store_grouping(run, %{
        niches: [%{name: "Pierwsza", intent: nil, reading: nil, phrase_ids: [first.id]}],
        rejected: [%{phrase_id: second.id, reason: "inna branża"}]
      })

    assert {:ok, %{niches: 1, kept: 2, rejected: 0}} =
             Niches.store_grouping(run, %{
               niches: [%{name: "Druga", intent: nil, reading: nil, phrase_ids: [first.id, second.id]}],
               rejected: []
             })

    assert [%Niche{id: niche_id, name: "Druga"}] =
             Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all()

    assert %RunPhrase{status: :kept, rejection_reason: nil, cluster_id: ^niche_id} = Repo.get!(RunPhrase, second.id)
  end

  test "storing a grouping without niches creates none and rejects every phrase" do
    run = insert(:run)
    [dropped, left_out] = insert_list(2, :run_phrase, run: run)

    assert {:ok, %{niches: 0, kept: 0, rejected: 2}} =
             Niches.store_grouping(run, %{niches: [], rejected: [%{phrase_id: dropped.id, reason: "inna branża"}]})

    assert Niche |> from(as: :niche) |> where([niche: niche], niche.run_id == ^run.id) |> Repo.all() == []
    assert %RunPhrase{status: :rejected, rejection_reason: "left out by the model"} = Repo.get!(RunPhrase, left_out.id)
  end

  test "storing a grouping leaves other runs' niches and phrases alone" do
    run = insert(:run)
    run_phrase = insert(:run_phrase, run: run)
    other_niche = insert(:niche)
    other_run_phrase = insert(:run_phrase, run: other_niche.run, niche: other_niche)

    {:ok, _counts} =
      Niches.store_grouping(run, %{
        niches: [%{name: "Nisza", intent: nil, reading: nil, phrase_ids: [run_phrase.id]}],
        rejected: []
      })

    assert Repo.get!(Niche, other_niche.id)
    assert %RunPhrase{status: :kept, cluster_id: other_cluster_id} = Repo.get!(RunPhrase, other_run_phrase.id)
    assert other_cluster_id == other_niche.id
  end

  test "a run's niches are listed in the model's order, with their phrase counts" do
    run = insert(:run)
    second = insert(:niche, run: run, position: 2)
    third = insert(:niche, run: run, position: 3)
    first = insert(:niche, run: run, position: 1)
    insert_list(2, :run_phrase, run: run, niche: first)
    insert(:run_phrase, run: run, niche: third)
    insert(:niche)

    niches = Niches.list_for_run(run)

    assert Enum.map(niches, & &1.id) == [first.id, second.id, third.id]
    assert Enum.map(niches, & &1.phrase_count) == [2, 0, 1]
  end

  test "picking a niche of a run awaiting a choice marks it chosen, creates its page and enqueues step 8" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)

    assert {:ok, %Page{status: :writing} = page} = Niches.choose(scope_for(run.account), niche.id)

    assert %Page{account_id: account_id, run_id: run_id, cluster_id: cluster_id} = Repo.get!(Page, page.id)
    assert {account_id, run_id, cluster_id} == {run.account_id, run.id, niche.id}
    assert Repo.get!(Niche, niche.id).status == :chosen
    assert Repo.get!(Run, run.id).status == :running
    assert_enqueued(worker: WriteBrief, args: %{run_id: run.id})
  end

  test "picking a niche tells the run's subscribers once, after the run is running with step 8 enqueued" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    run_id = run.id
    Research.subscribe(run)

    {:ok, _page} = Niches.choose(scope_for(run.account), niche.id)

    assert_receive {:run_updated, ^run_id}
    refute_receive {:run_updated, _run_id}
    assert Repo.get!(Run, run.id).status == :running
    assert_enqueued(worker: WriteBrief, args: %{run_id: run.id})
  end

  test "picking a niche again while its brief is being written enqueues no second step 8 job" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    scope = scope_for(run.account)

    {:ok, first_page} = Niches.choose(scope, niche.id)

    assert {:ok, %Page{id: page_id, status: :writing}} = Niches.choose(scope, niche.id)
    assert page_id == first_page.id
    assert [_one_job] = all_enqueued(worker: WriteBrief)

    assert Page
           |> from(as: :page)
           |> where([page: page], page.run_id == ^run.id)
           |> Repo.aggregate(:count) == 1
  end

  test "picking a niche whose page is written returns it without writing it again" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run, status: :chosen)
    page = insert(:page, run: run, niche: niche, status: :ready)

    assert {:ok, %Page{id: page_id, status: :ready}} = Niches.choose(scope_for(run.account), niche.id)
    assert page_id == page.id
    assert all_enqueued(worker: WriteBrief) == []
    assert Repo.get!(Run, run.id).status == :awaiting_choice
  end

  test "picking a niche whose page failed writes it again" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run, status: :chosen)

    page =
      insert(:page, run: run, niche: niche, status: :failed, error: "The model returned an invalid page plan", brief: nil)

    assert {:ok, %Page{id: page_id, status: :writing, error: nil}} = Niches.choose(scope_for(run.account), niche.id)
    assert page_id == page.id
    assert_enqueued(worker: WriteBrief, args: %{run_id: run.id})
  end

  test "failed briefs don't count toward the run's brief cap, so another niche can still be picked" do
    run = run_awaiting_choice()
    insert_list(Billing.offer().briefs_per_research - 1, :page, run: run, status: :ready)
    insert(:page, run: run, status: :failed, error: "The model returned an invalid page plan", brief: nil)
    niche = insert(:niche, run: run)

    assert {:ok, %Page{status: :writing}} = Niches.choose(scope_for(run.account), niche.id)
    assert_enqueued(worker: WriteBrief, args: %{run_id: run.id})
  end

  test "at the run's brief cap a niche whose brief exists still returns it" do
    run = run_awaiting_choice()
    insert_list(Billing.offer().briefs_per_research - 1, :page, run: run, status: :ready)
    niche = insert(:niche, run: run, status: :chosen)
    page = insert(:page, run: run, niche: niche, status: :ready)

    assert {:ok, %Page{id: page_id}} = Niches.choose(scope_for(run.account), niche.id)
    assert page_id == page.id
    assert all_enqueued(worker: WriteBrief) == []
  end

  test "at the run's brief cap a new niche can't be picked and nothing starts" do
    run = run_awaiting_choice()
    insert_list(Billing.offer().briefs_per_research, :page, run: run, status: :ready)
    niche = insert(:niche, run: run)

    assert {:error, :brief_limit_reached} = Niches.choose(scope_for(run.account), niche.id)
    assert Repo.get!(Niche, niche.id).status == :proposed
    assert Pages.page_for_niche(niche) == nil
    assert Repo.get!(Run, run.id).status == :awaiting_choice
    assert all_enqueued() == []
  end

  test "at the run's brief cap a niche whose brief failed can't be written again" do
    run = run_awaiting_choice()
    insert_list(Billing.offer().briefs_per_research, :page, run: run, status: :ready)
    niche = insert(:niche, run: run, status: :chosen)

    failed =
      insert(:page, run: run, niche: niche, status: :failed, error: "The model returned an invalid page plan", brief: nil)

    assert {:error, :brief_limit_reached} = Niches.choose(scope_for(run.account), niche.id)
    assert Repo.get!(Page, failed.id).status == :failed
    assert all_enqueued() == []
  end

  test "another niche can't be picked while step 8 is still running after storing its brief" do
    run =
      insert(:run, status: :running, steps: 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps())

    written_niche = insert(:niche, run: run, status: :chosen)
    insert(:page, run: run, niche: written_niche, status: :ready)
    niche = insert(:niche, run: run)

    assert {:error, :run_busy} = Niches.choose(scope_for(run.account), niche.id)
    assert Repo.get!(Niche, niche.id).status == :proposed
    assert Pages.page_for_niche(niche) == nil
    assert all_enqueued() == []
  end

  test "a niche can't be picked while a step of a failed run is still queued" do
    run =
      insert(:run, status: :failed, steps: 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :queued) |> build_run_steps())

    insert(:page, run: run, status: :ready)
    niche = insert(:niche, run: run)

    assert {:error, :run_busy} = Niches.choose(scope_for(run.account), niche.id)
    assert Repo.get!(Niche, niche.id).status == :proposed
    assert Pages.page_for_niche(niche) == nil
    assert all_enqueued() == []
  end

  test "a niche can't be picked on a stopped run" do
    run = insert(:run, status: :stopped, steps: build_run_steps(Map.new(1..8, &{&1, :done})))
    insert(:page, run: run, status: :ready)
    niche = insert(:niche, run: run)

    assert {:error, :run_not_ready} = Niches.choose(scope_for(run.account), niche.id)
    assert Pages.page_for_niche(niche) == nil
    assert all_enqueued() == []
  end

  test "another Account's niche can't be picked and nothing changes" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)

    assert {:error, :not_found} = Niches.choose(scope_for(insert(:account)), niche.id)

    assert Repo.get!(Niche, niche.id).status == :proposed
    assert Repo.all(Page) == []
    assert all_enqueued() == []
  end

  test "a niche can't be picked while the run is still running its first steps" do
    run = insert(:run, status: :running, steps: build_run_steps(%{1 => :done, 2 => :running}))
    niche = insert(:niche, run: run)

    assert {:error, :run_not_ready} = Niches.choose(scope_for(run.account), niche.id)
    assert Repo.get!(Niche, niche.id).status == :proposed
    assert all_enqueued() == []
  end

  test "a second niche can't be picked while another page of the run is being written" do
    run = run_awaiting_choice()
    [first, second] = insert_list(2, :niche, run: run)
    scope = scope_for(run.account)
    {:ok, _page} = Niches.choose(scope, first.id)

    Run
    |> from(as: :run)
    |> where([run: stored_run], stored_run.id == ^run.id)
    |> Repo.update_all(set: [status: :awaiting_choice])

    assert {:error, :brief_in_progress} = Niches.choose(scope, second.id)
    assert Repo.get!(Niche, second.id).status == :proposed
    assert [_one_job] = all_enqueued(worker: WriteBrief)
  end

  test "a rejected niche can't be picked" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run, status: :rejected)

    assert {:error, :not_choosable} = Niches.choose(scope_for(run.account), niche.id)
    assert all_enqueued() == []
  end

  test "a proposed niche can be rejected" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)

    assert {:ok, %Niche{id: niche_id, status: :rejected}} = Niches.reject(scope_for(run.account), niche.id)
    assert niche_id == niche.id
    assert Repo.get!(Niche, niche.id).status == :rejected
  end

  test "a chosen niche can't be rejected" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run, status: :chosen)

    assert {:error, :not_rejectable} = Niches.reject(scope_for(run.account), niche.id)
    assert Repo.get!(Niche, niche.id).status == :chosen
  end

  test "another Account's niche can't be rejected" do
    niche = insert(:niche, run: run_awaiting_choice())

    assert {:error, :not_found} = Niches.reject(scope_for(insert(:account)), niche.id)
    assert Repo.get!(Niche, niche.id).status == :proposed
  end

  test "a niche is found only through its run's Account" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)

    assert %Niche{id: niche_id} = Niches.get_niche(scope_for(run.account), niche.id)
    assert niche_id == niche.id
    assert Niches.get_niche(scope_for(insert(:account)), niche.id) == nil
    assert Niches.get_niche(scope_for(run.account), "nie-liczba") == nil
  end

  test "a niche's page goes with it when step 4 runs again" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run, status: :chosen)
    page = insert(:page, run: run, niche: niche)
    run_phrase = insert(:run_phrase, run: run, niche: niche)

    {:ok, _counts} =
      Niches.store_grouping(run, %{
        niches: [%{name: "Nowa nisza", intent: nil, reading: nil, phrase_ids: [run_phrase.id]}],
        rejected: []
      })

    assert Repo.get(Page, page.id) == nil
    assert Pages.get_page(scope_for(run.account), page.id) == nil
  end

  test "a run stopped after Step 7 refuses a choice until it is resumed" do
    run = insert(:run, status: :stopped, steps: 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :queued) |> build_run_steps())
    niche = insert(:niche, run: run)

    assert {:error, :run_not_ready} = Niches.choose(scope_for(run.account), niche.id)
  end

  test "a run that failed before Step 7 refuses a choice" do
    run = insert(:run, status: :failed, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :failed}))
    niche = insert(:niche, run: run)

    assert {:error, :run_not_ready} = Niches.choose(scope_for(run.account), niche.id)
  end

  test "a run whose Step 8 failed lets the User choose again" do
    run = insert(:run, status: :failed, steps: 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :failed) |> build_run_steps())
    niche = insert(:niche, run: run)

    assert {:ok, %Page{status: :writing}} = Niches.choose(scope_for(run.account), niche.id)
  end

  test "the results list of Niches has each one's Demand, CPC and pooled competition" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: 130, cpc: "0.40"})
    second = phrase_in_niche(run, niche, %{volume: 70, cpc: nil})
    insert(:serp_assessment, run: run, phrase: first.phrase, labels: labels(%{"forum" => 2, "blog" => 1}))
    insert(:serp_assessment, run: run, phrase: second.phrase, labels: labels(%{"blog" => 2}))

    assert [%{niche: %Niche{id: niche_id}, demand: 200, cpc: cpc, competition: competition}] =
             Niches.list_summaries(run)

    assert niche_id == niche.id
    assert Decimal.equal?(cpc, Decimal.new("0.40"))
    assert competition == %{verdict: :weak, holders: "guides and blogs, forums"}
  end

  test "the results list keeps rejected Niches and says when none of a Niche's Phrases was checked" do
    run = run_awaiting_choice()
    rejected = insert(:niche, run: run, status: :rejected)
    phrase_in_niche(run, rejected, %{volume: nil, cpc: nil})
    unchecked = insert(:niche, run: run)
    phrase_in_niche(run, unchecked, %{volume: 40, cpc: "0.20"})

    assert [first, second] = Niches.list_summaries(run)
    assert %{niche: %Niche{id: rejected_id}, demand: 0, cpc: nil} = first
    assert %{niche: %Niche{id: unchecked_id}, competition: nil} = second
    assert {rejected_id, unchecked_id} == {rejected.id, unchecked.id}
  end

  test "a summary carries the Niche's Recommendation, place, beatable share and who holds its first pages" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    first = phrase_in_niche(run, niche, %{volume: skip_below(), cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 1, cpc: nil})
    insert(:serp_assessment, run: run, phrase: first.phrase, labels: labels(%{"blog" => 2, "direct_competitor" => 1}))
    insert(:serp_assessment, run: run, phrase: second.phrase, labels: labels(%{"forum" => 2, "portal" => 1}))

    assert [summary] = Niches.list_summaries(run)

    assert %{recommendation: :go, place: :country, first_page: %{direct: 1, weak: 4, other: 1, total: 6}} = summary
    assert summary.beatable_share == 4 / 6
  end

  test "a Niche searched enough whose first page wasn't checked is Harder, with no first-page figures" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: skip_below(), cpc: nil})

    assert [%{recommendation: :harder, beatable_share: nil, first_page: nil}] = Niches.list_summaries(run)
  end

  test "a Niche searched less than the cut-off is Skip even with a weak first page" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: skip_below() - 1, cpc: nil})
    insert(:serp_assessment, run: run, phrase: phrase.phrase, labels: labels(%{"blog" => 3}))

    assert [%{recommendation: :skip}] = Niches.list_summaries(run)
  end

  test "a run judged on its city uses the city cut-off" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_456,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: skip_below() * 10, cpc: nil})
    insert(:metrics, phrase: phrase.phrase, location_code: 9_990_456, search_volume: city_skip_below())
    insert(:serp_assessment, run: run, phrase: phrase.phrase, labels: labels(%{"blog" => 3}))

    assert [%{recommendation: :go, place: :city, demand: demand}] = Niches.list_summaries(run)
    assert demand == city_skip_below()
  end

  test "a run judged on its city skips a Niche searched less than the city cut-off" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_789,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: skip_below() * 10, cpc: nil})
    insert(:metrics, phrase: phrase.phrase, location_code: 9_990_789, search_volume: city_skip_below() - 1)

    assert [%{recommendation: :skip, place: :city}] = Niches.list_summaries(run)
  end

  test "a Niche left with no kept Phrase is not listed, though it stays stored" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_321,
        steps: steps_through_recommendations()
      )

    searched = insert(:niche, run: run)
    emptied = insert(:niche, run: run)
    phrase = phrase_in_niche(run, searched, %{volume: skip_below(), cpc: nil})
    insert(:metrics, phrase: phrase.phrase, location_code: 9_990_321, search_volume: city_skip_below())
    phrase_in_niche(run, nil, %{volume: skip_below(), cpc: nil, status: :rejected})

    assert [%{niche: %Niche{id: searched_id}, place: :city}] = Niches.list_summaries(run)
    assert searched_id == searched.id
    assert Repo.get(Niche, emptied.id)
  end

  test "a run without kept Phrases is judged on the country" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_654,
        steps: steps_through_recommendations()
      )

    rejected = phrase_in_niche(run, nil, %{volume: skip_below(), cpc: nil, status: :rejected})
    insert(:metrics, phrase: rejected.phrase, location_code: 9_990_654, search_volume: city_skip_below())

    assert Phrases.judged_place(run) == :country
  end

  test "a city run whose only city-searched Phrase is in no Niche judges every Niche on the city" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_987,
        steps: steps_through_recommendations()
      )

    for niche <- insert_list(2, :niche, run: run), do: phrase_in_niche(run, niche, %{volume: nil, cpc: nil})
    ungrouped = phrase_in_niche(run, nil, %{volume: skip_below(), cpc: nil})
    insert(:metrics, phrase: ungrouped.phrase, location_code: 9_990_987, search_volume: city_skip_below())

    assert [%{place: :city, demand: 0}, %{place: :city, demand: 0}] = Niches.list_summaries(run)
  end

  test "the results list orders Niches Go, then Harder, then Skip, whatever the model's order" do
    run = run_awaiting_choice()
    skip = insert(:niche, run: run)
    harder = insert(:niche, run: run)
    go = insert(:niche, run: run)
    phrase_in_niche(run, skip, %{volume: skip_below() - 1, cpc: nil})
    harder_phrase = phrase_in_niche(run, harder, %{volume: skip_below() * 5, cpc: nil})
    go_phrase = phrase_in_niche(run, go, %{volume: skip_below(), cpc: nil})
    insert(:serp_assessment, run: run, phrase: harder_phrase.phrase, labels: labels(%{"direct_competitor" => 3}))
    insert(:serp_assessment, run: run, phrase: go_phrase.phrase, labels: labels(%{"blog" => 3}))

    assert run |> Niches.list_summaries() |> Enum.map(& &1.niche.id) == [go.id, harder.id, skip.id]
  end

  test "a run whose Step 7 stored the old output gets its Recommendations from its stored data" do
    old_output = %{"niches" => 1, "worth" => 1, "weights" => %{"volume" => 0.4, "cpc" => 0.3, "weakness" => 0.3}}
    run = insert(:run, status: :awaiting_choice, steps: build_run_steps(Map.new(1..7, &{&1, :done}), %{7 => old_output}))
    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: skip_below(), cpc: "0.50"})
    insert(:serp_assessment, run: run, phrase: phrase.phrase, labels: labels(%{"forum" => 3}))

    assert [%{recommendation: :go, niche: %Niche{id: niche_id}}] = Niches.list_summaries(run)
    assert niche_id == niche.id
  end

  test "a Niche's detail lists its kept Phrases with Volumes, CPC and who holds their top 10" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_123,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    checked = phrase_in_niche(run, niche, %{volume: 90, cpc: "0.30"})
    insert(:metrics, phrase: checked.phrase, location_code: 9_990_123, search_volume: 9)
    unchecked = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    phrase_in_niche(run, niche, %{volume: 500, cpc: "1.00", status: :rejected})
    insert(:serp_assessment, run: run, phrase: checked.phrase, labels: labels(%{"portal" => 3, "blog" => 1}))

    detail = Niches.niche_detail(run, niche)

    assert [first, second] = detail.phrases

    assert %{id: first_id, volume: 90, city_volume: 9, holders: "big portals, guides and blogs", currency: "USD"} =
             first

    assert first_id == checked.id
    assert Decimal.equal?(first.cpc, Decimal.new("0.30"))
    assert %{volume: 30, city_volume: nil, holders: nil, cpc: nil} = second
    assert second.phrase == unchecked.phrase.phrase
    assert detail.page == nil
  end

  test "a city-judged Niche's detail lists its Phrases highest city Volume first, those without one last" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_131,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    country_top = phrase_in_niche(run, niche, %{volume: 900, cpc: nil})
    city_top = phrase_in_niche(run, niche, %{volume: 300, cpc: nil})
    no_city = phrase_in_niche(run, niche, %{volume: 600, cpc: nil})
    city_second = phrase_in_niche(run, niche, %{volume: 100, cpc: nil})
    insert(:metrics, phrase: country_top.phrase, location_code: 9_990_131, search_volume: 20)
    insert(:metrics, phrase: city_top.phrase, location_code: 9_990_131, search_volume: 80)
    insert(:metrics, phrase: city_second.phrase, location_code: 9_990_131, search_volume: 50)

    detail = Niches.niche_detail(run, niche, :city)

    assert Enum.map(detail.phrases, & &1.id) == [city_top.id, city_second.id, country_top.id, no_city.id]
  end

  test "a country-judged Niche's detail lists its Phrases highest country Volume first, those without one last" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    unmeasured = phrase_in_niche(run, niche, %{volume: nil, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 40, cpc: nil})
    first = phrase_in_niche(run, niche, %{volume: 70, cpc: nil})

    detail = Niches.niche_detail(run, niche, :country)

    assert Enum.map(detail.phrases, & &1.id) == [first.id, second.id, unmeasured.id]
  end

  test "a Niche's detail marks its Quick Wins and counts them" do
    run =
      insert(:run,
        mode: :existing_site,
        domain: "strona-testowa.pl",
        status: :awaiting_choice,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    quick_win = phrase_in_niche(run, niche, %{volume: 90, cpc: nil})
    top = phrase_in_niche(run, niche, %{volume: 60, cpc: nil})
    unranked = phrase_in_niche(run, niche, %{volume: 30, cpc: nil})
    quick_win |> Ecto.Changeset.change(current_position: Decimal.new("12.0")) |> Repo.update!()
    top |> Ecto.Changeset.change(current_position: Decimal.new("2.0")) |> Repo.update!()

    detail = Niches.niche_detail(run, niche)

    assert Enum.map(detail.phrases, &{&1.id, &1.quick_win?}) == [
             {quick_win.id, true},
             {top.id, false},
             {unranked.id, false}
           ]

    assert detail.quick_win_count == 1
  end

  test "a Niche's detail has no best position and no first pages when none of its Phrases ranks or was checked" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 50, cpc: nil})

    assert %{first_pages: [], best_position: nil} = Niches.niche_detail(run, niche)
  end

  test "a Niche's detail has the best Current Position among its Phrases and its page" do
    run =
      insert(:run,
        mode: :existing_site,
        domain: "przyklad-testowy.pl",
        status: :awaiting_choice,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run, status: :chosen)
    page = insert(:page, run: run, niche: niche)

    for position <- ["14.2", "9.6", nil] do
      run_phrase = phrase_in_niche(run, niche, %{volume: 10, cpc: nil})
      run_phrase |> Ecto.Changeset.change(current_position: position && Decimal.new(position)) |> Repo.update!()
    end

    detail = Niches.niche_detail(run, niche)

    assert Decimal.equal?(detail.best_position, Decimal.new("9.6"))
    assert detail.page.id == page.id
  end

  test "a Niche's detail carries its monthly searches, oldest month first" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza trendu"))

    insert(:metrics,
      phrase: phrase,
      location_code: run.location_code,
      search_volume: 25,
      trend: [
        %{"year" => 2026, "month" => 10, "search_volume" => 25},
        %{"year" => 2026, "month" => 9, "search_volume" => 15}
      ]
    )

    insert(:run_phrase, run: run, phrase: phrase, niche: niche)

    assert %{trend: [%{year: 2026, month: 9, volume: 15}, %{year: 2026, month: 10, volume: 25}]} =
             Niches.niche_detail(run, niche)
  end

  test "a Niche's detail has an empty trend when no Phrase has monthly figures" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: 50, cpc: nil})

    assert %{trend: []} = Niches.niche_detail(run, niche)
  end

  test "a city run's Niche detail carries the city's monthly searches" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_247,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: 400, cpc: nil})

    insert(:metrics,
      phrase: phrase.phrase,
      location_code: 9_990_247,
      search_volume: 12,
      trend: [%{"year" => 2026, "month" => 10, "search_volume" => 12}]
    )

    assert %{trend: [%{year: 2026, month: 10, volume: 12}]} = Niches.niche_detail(run, niche)
  end

  test "a Niche's detail takes its trend from the place it is given" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_248,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza miejsca"))

    insert(:metrics,
      phrase: phrase,
      location_code: run.location_code,
      search_volume: 400,
      trend: [%{"year" => 2026, "month" => 10, "search_volume" => 400}]
    )

    insert(:metrics,
      phrase: phrase,
      location_code: 9_990_248,
      search_volume: 12,
      trend: [%{"year" => 2026, "month" => 10, "search_volume" => 12}]
    )

    insert(:run_phrase, run: run, phrase: phrase, niche: niche)

    assert %{trend: [%{year: 2026, month: 10, volume: 400}]} = Niches.niche_detail(run, niche, :country)
  end

  test "the run's Answer sums the Demand of the Niches on offer and names their most typed Phrase" do
    run = run_awaiting_choice()
    go = insert(:niche, run: run)
    harder = insert(:niche, run: run)
    rejected = insert(:niche, run: run, status: :rejected)
    top = phrase_in_niche(run, go, %{volume: skip_below(), cpc: "0.80"})
    phrase_in_niche(run, harder, %{volume: 1, cpc: nil})
    phrase_in_niche(run, harder, %{volume: nil, cpc: nil})
    phrase_in_niche(run, rejected, %{volume: skip_below() - 1, cpc: nil})
    insert(:serp_assessment, run: run, phrase: top.phrase, labels: labels(%{"blog" => 3}))

    assert %{
             band: :some,
             demand: demand,
             place: :country,
             niches: 2,
             checked: 1,
             weak: 1,
             phrases: 3,
             top_phrase: %{phrase: top_text, volume: top_volume, cpc: cpc, currency: "USD"}
           } = Niches.answer(run, Niches.list_summaries(run))

    assert demand == skip_below() + 1
    assert {top_text, top_volume} == {top.phrase.phrase, skip_below()}
    assert Decimal.equal?(cpc, Decimal.new("0.80"))
  end

  test "the run's Answer neither counts nor names a Phrase of a Rejected Niche" do
    run = run_awaiting_choice()
    on_offer = insert(:niche, run: run)
    rejected = insert(:niche, run: run, status: :rejected)
    top = phrase_in_niche(run, on_offer, %{volume: 5, cpc: nil})
    phrase_in_niche(run, rejected, %{volume: many_from(), cpc: nil})

    assert %{phrases: 1, top_phrase: %{phrase: top_text}} = Niches.answer(run, Niches.list_summaries(run))
    assert top_text == top.phrase.phrase
  end

  test "the run's Answer neither counts nor names a Phrase in no Niche" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    top = phrase_in_niche(run, niche, %{volume: 5, cpc: nil})
    phrase_in_niche(run, nil, %{volume: many_from(), cpc: nil})

    assert %{phrases: 1, top_phrase: %{phrase: top_text}} = Niches.answer(run, Niches.list_summaries(run))
    assert top_text == top.phrase.phrase
  end

  test "a run whose Niches' Demand reaches the many cut-off gets the many Answer" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: many_from(), cpc: nil})

    assert %{band: :many} = Niches.answer(run, Niches.list_summaries(run))
  end

  test "a run judged on its city gets its Answer from the city cut-offs and the city's currency" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_246,
        steps: steps_through_recommendations()
      )

    niche = insert(:niche, run: run)
    phrase = phrase_in_niche(run, niche, %{volume: skip_below() - 1, cpc: "0.40"})

    insert(:metrics,
      phrase: phrase.phrase,
      location_code: 9_990_246,
      search_volume: city_many_from(),
      cpc: Decimal.new("1.60"),
      currency: "PLN"
    )

    assert %{
             band: :many,
             place: :city,
             skip_below: skip_cut_off,
             many_from: many_cut_off,
             top_phrase: %{volume: volume, cpc: cpc, currency: "PLN"}
           } = Niches.answer(run, Niches.list_summaries(run))

    assert {skip_cut_off, many_cut_off} == {city_skip_below(), city_many_from()}

    assert volume == city_many_from()
    assert Decimal.equal?(cpc, Decimal.new("1.60"))
  end

  test "a run searched less than the skip cut-off gets the almost-nobody Answer" do
    run = run_awaiting_choice()
    niche = insert(:niche, run: run)
    phrase_in_niche(run, niche, %{volume: skip_below() - 1, cpc: nil})

    assert %{band: :none} = Niches.answer(run, Niches.list_summaries(run))
  end

  test "a run without Niches has no Niche to choose, no Phrase counted and no most typed Phrase" do
    run = run_awaiting_choice()
    phrase_in_niche(run, nil, %{volume: 30, cpc: nil})

    assert %{band: :no_niches, niches: 0, phrases: 0, top_phrase: nil, place: :country} = Niches.answer(run, [])
  end

  test "a city run without Niches is still judged on the city its kept Phrases are searched in" do
    run =
      insert(:run,
        status: :awaiting_choice,
        city: "Płock",
        city_location_code: 9_990_249,
        steps: steps_through_recommendations()
      )

    phrase = phrase_in_niche(run, nil, %{volume: 300, cpc: nil})
    insert(:metrics, phrase: phrase.phrase, location_code: 9_990_249, search_volume: 3)

    assert %{band: :no_niches, place: :city} = Niches.answer(run, Niches.list_summaries(run))
  end

  test "a whole-world run is judged worldwide with the country cut-offs" do
    run = insert(:whole_world_run, status: :awaiting_choice, steps: steps_through_recommendations())
    go = insert(:niche, run: run)
    skip = insert(:niche, run: run)
    go_phrase = phrase_in_niche(run, go, %{volume: skip_below(), cpc: nil})
    phrase_in_niche(run, skip, %{volume: skip_below() - 1, cpc: nil})
    insert(:serp_assessment, run: run, phrase: go_phrase.phrase, labels: labels(%{"blog" => 3}))

    summaries = Niches.list_summaries(run)

    assert [%{recommendation: :go, place: :world}, %{recommendation: :skip, place: :world}] = summaries

    assert %{place: :world, skip_below: skip_cut_off, many_from: many_cut_off} = Niches.answer(run, summaries)
    assert {skip_cut_off, many_cut_off} == {skip_below(), many_from()}
    assert Niches.skip_cut_off(:world) == skip_below()
  end

  test "a whole-world run without Niches is still judged worldwide" do
    run = insert(:whole_world_run, status: :awaiting_choice, steps: steps_through_recommendations())

    assert %{band: :no_niches, place: :world} = Niches.answer(run, [])
  end

  test "a whole-world Niche's detail lists its Phrases highest worldwide Volume first, those without one last" do
    run = insert(:whole_world_run, status: :awaiting_choice, steps: steps_through_recommendations())
    niche = insert(:niche, run: run)
    unmeasured = phrase_in_niche(run, niche, %{volume: nil, cpc: nil})
    second = phrase_in_niche(run, niche, %{volume: 40, cpc: nil})
    first = phrase_in_niche(run, niche, %{volume: 70, cpc: nil})

    detail = Niches.niche_detail(run, niche)

    assert Enum.map(detail.phrases, & &1.id) == [first.id, second.id, unmeasured.id]
  end

  defp scope_for(account), do: Scope.for_user(build(:user), account)

  defp run_awaiting_choice do
    insert(:run, status: :awaiting_choice, steps: steps_through_recommendations())
  end

  defp skip_below, do: Application.fetch_env!(:dirmoon, Niches)[:skip_below]

  defp city_skip_below, do: Application.fetch_env!(:dirmoon, Niches)[:city_skip_below]

  defp many_from, do: Application.fetch_env!(:dirmoon, Niches)[:many_from]

  defp city_many_from, do: Application.fetch_env!(:dirmoon, Niches)[:city_many_from]

  defp steps_through_recommendations, do: build_run_steps(Map.new(1..7, &{&1, :done}))

  defp phrase_in_niche(run, niche, metrics) do
    phrase = insert(:phrase, phrase: unique_phrase_text("fraza niszy"))

    if metrics.volume || metrics.cpc do
      insert(:metrics,
        phrase: phrase,
        location_code: Run.market_location_code(run),
        search_volume: metrics.volume,
        cpc: metrics.cpc && Decimal.new(metrics.cpc)
      )
    end

    insert(:run_phrase, run: run, phrase: phrase, niche: niche, status: Map.get(metrics, :status, :kept))
  end

  defp labels(counts_by_page_type) do
    counts_by_page_type
    |> Enum.flat_map(fn {page_type, count} -> List.duplicate(page_type, count) end)
    |> Enum.with_index(1)
    |> Enum.map(fn {page_type, position} -> %{"position" => position, "page_type" => page_type} end)
  end
end
