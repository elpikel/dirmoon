defmodule Dirmoon.ResearchTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  alias Dirmoon.Accounts.Scope
  alias Dirmoon.Billing
  alias Dirmoon.Markets
  alias Dirmoon.Research
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.SiteScans.SiteScan
  alias Dirmoon.Workers.ExpandPhrases
  alias Dirmoon.Workers.FetchVolumes
  alias Dirmoon.Workers.GenerateSeeds
  alias Dirmoon.Workers.ScanSite
  alias Dirmoon.Workers.WriteBrief

  test "starting a run creates it in the user's Account with eight waiting Steps" do
    scope = scope_for(insert(:account))

    assert {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert run.account_id == scope.account.id
    assert run.status == :running
    assert run |> Repo.preload(:steps) |> Map.fetch!(:steps) |> Enum.map(& &1.status) == List.duplicate(:waiting, 8)
  end

  test "starting a run enqueues Step 1" do
    scope = scope_for(insert(:account))

    {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert_enqueued(worker: GenerateSeeds, args: %{run_id: run.id}, queue: :pipeline)
  end

  test "starting a run stores the chosen country and language with the country's location code and both names" do
    scope = scope_for(insert(:account))
    country = insert(:market_country)
    language = insert(:market_language)
    attrs = %{valid_run_attrs() | "country_code" => country.country_code, "language_code" => language.language_code}

    {:ok, run} = Research.start_run(scope, attrs)

    assert %Run{} = stored = Repo.reload!(run)
    assert stored.country_code == country.country_code
    assert stored.location_code == country.location_code
    assert stored.country_name == country.name
    assert stored.language_code == language.language_code
    assert stored.language_name == language.name
  end

  test "a run started with the city its typed name was checked to mean keeps that city's name and location code" do
    scope = scope_for(insert(:account))
    attrs = %{valid_run_attrs() | "city" => "portland"}

    {:ok, run} = Research.start_run(scope, attrs, city: %{location_code: 1_024_543, name: "Portland, Oregon"})

    assert %Run{city: "Portland, Oregon", city_location_code: 1_024_543} = Repo.reload!(run)
  end

  test "a whole-world run keeps no city, whatever was checked" do
    scope = scope_for(insert(:account))
    insert(:market_country, country_code: Markets.first_page_country_code())
    attrs = %{valid_run_attrs() | "country_code" => ""}

    {:ok, run} = Research.start_run(scope, attrs, city: %{location_code: 1_024_543, name: "Portland, Oregon"})

    assert %Run{city: nil, city_location_code: nil} = Repo.reload!(run)
  end

  test "a posted location code is ignored: the run takes the stored country's" do
    scope = scope_for(insert(:account))
    country = insert(:market_country)
    attrs = Map.merge(valid_run_attrs(), %{"country_code" => country.country_code, "location_code" => "1"})

    {:ok, run} = Research.start_run(scope, attrs)

    assert run.location_code == country.location_code
  end

  test "a run with no country targets the whole world and keeps the stored country its first pages are read from" do
    scope = scope_for(insert(:account))
    first_page_country = insert(:market_country, country_code: Markets.first_page_country_code())

    {:ok, run} = Research.start_run(scope, %{valid_run_attrs() | "country_code" => ""})

    assert %Run{country_code: nil, country_name: nil, location_code: nil} = stored = Repo.reload!(run)
    assert stored.first_page_country_code == first_page_country.country_code
    assert stored.first_page_country_name == first_page_country.name
    assert stored.first_page_location_code == first_page_country.location_code
    assert_enqueued(worker: GenerateSeeds, args: %{run_id: run.id})
  end

  test "a country run keeps no first-page country of its own" do
    scope = scope_for(insert(:account))
    insert(:market_country, country_code: Markets.first_page_country_code())

    {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert %Run{first_page_country_code: nil, first_page_country_name: nil, first_page_location_code: nil} =
             Repo.reload!(run)
  end

  test "a city sent with no country is dropped: a whole-world run has no city" do
    scope = scope_for(insert(:account))
    insert(:market_country, country_code: Markets.first_page_country_code())

    {:ok, run} = Research.start_run(scope, Map.merge(valid_run_attrs(), %{"country_code" => "", "city" => "Gdańsk"}))

    assert %Run{country_code: nil, city: nil} = Repo.reload!(run)
  end

  test "an Existing Site run can't target the whole world" do
    scope = scope_for(insert(:account))
    insert(:market_country, country_code: Markets.first_page_country_code())

    attrs =
      Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "kkadwokat.pl", "country_code" => ""})

    assert {:error, changeset} = Research.start_run(scope, attrs)

    assert %{country_code: ["can't be blank"]} = errors_on(changeset)
  end

  test "a run without a description is rejected with an error on the description" do
    scope = scope_for(insert(:account))

    assert {:error, changeset} = Research.start_run(scope, %{valid_run_attrs() | "description" => "  "})

    assert %{description: [_message]} = errors_on(changeset)
    refute_enqueued(worker: GenerateSeeds)
  end

  test "an Existing Site run without a domain is rejected with an error on the domain" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => ""})

    assert {:error, changeset} = Research.start_run(scope, attrs)

    assert %{domain: [_message]} = errors_on(changeset)
  end

  test "the domain of an Existing Site run is stored normalised" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "https://www.KKadwokat.pl/"})

    {:ok, run} = Research.start_run(scope, attrs)

    assert Repo.reload!(run).domain == "kkadwokat.pl"
  end

  test "starting an Existing Site research stores its Site Scan, scanning" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "kancelaria-testowa.example"})

    {:ok, run} = Research.start_run(scope, attrs)

    assert %SiteScan{status: :scanning} = Repo.get_by(SiteScan, run_id: run.id)
  end

  test "starting an Existing Site research enqueues its Site Scan's job" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "kancelaria-testowa.example"})

    {:ok, run} = Research.start_run(scope, attrs)

    site_scan = Repo.get_by!(SiteScan, run_id: run.id)
    assert_enqueued(worker: ScanSite, args: %{site_scan_id: site_scan.id}, queue: :site_scan)
  end

  test "a request paid for the research before it started is recorded on the run, in its API Cost" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "kancelaria-testowa.example"})

    {:ok, run} = Research.start_run(scope, attrs, ledger_entries: [draft_entry()])

    assert [%ApiRequest{service: "llm", operation: "describe_site"}] = Repo.all_by(ApiRequest, run_id: run.id)
    assert Decimal.equal?(Research.run_cost(run), Decimal.new("0.004"))
  end

  test "a rejected research records none of the requests paid before it" do
    scope = scope_for(insert(:account))
    attrs = Map.put(valid_run_attrs(), "description", " ")

    {:error, _changeset} = Research.start_run(scope, attrs, ledger_entries: [draft_entry()])

    assert Repo.all(ApiRequest) == []
  end

  test "a research started without paid requests has no API Cost yet" do
    scope = scope_for(insert(:account))

    {:ok, run} = Research.start_run(scope, valid_run_attrs(), [])

    assert Decimal.equal?(Research.run_cost(run), Decimal.new(0))
  end

  test "a malformed paid request stops the research from starting at all" do
    scope = scope_for(insert(:account))

    assert_raise FunctionClauseError, fn ->
      Research.start_run(scope, valid_run_attrs(), ledger_entries: [%{draft_entry() | response: "opis"}])
    end

    assert Repo.all(Run) == []
  end

  test "starting a New Idea research starts no Site Scan" do
    scope = scope_for(insert(:account))

    {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert Repo.get_by(SiteScan, run_id: run.id) == nil
    refute_enqueued(worker: ScanSite)
  end

  test "a rejected Existing Site research starts no Site Scan" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "not a domain"})

    {:error, _changeset} = Research.start_run(scope, attrs)

    assert Repo.aggregate(SiteScan, :count) == 0
    refute_enqueued(worker: ScanSite)
  end

  test "starting an Existing Site research writes nothing to the shared market tables" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "kancelaria-testowa.example"})
    shared_rows_before = shared_market_rows()

    {:ok, _run} = Research.start_run(scope, attrs)

    assert shared_market_rows() == shared_rows_before
  end

  test "stopping a running run cancels its pending jobs" do
    scope = scope_for(insert(:account))
    {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert {:ok, _run} = Research.stop_run(scope, run.id)

    refute_enqueued(worker: GenerateSeeds, args: %{run_id: run.id})
  end

  test "stopping a running run marks it stopped" do
    scope = scope_for(insert(:account))
    {:ok, run} = Research.start_run(scope, valid_run_attrs())

    assert {:ok, %Run{status: :stopped}} = Research.stop_run(scope, run.id)
    assert Repo.reload!(run).status == :stopped
  end

  test "stopping a run leaves other runs' jobs enqueued" do
    scope = scope_for(insert(:account))
    {:ok, run} = Research.start_run(scope, valid_run_attrs())
    {:ok, other_run} = Research.start_run(scope, valid_run_attrs())

    {:ok, _run} = Research.stop_run(scope, run.id)

    assert_enqueued(worker: GenerateSeeds, args: %{run_id: other_run.id})
  end

  test "stopping and then resuming a run returns it with its Steps in order each time" do
    account = insert(:account)
    run = insert(:run, account: account, status: :running, steps: build_run_steps(%{1 => :done, 2 => :running}))

    assert {:ok, %Run{status: :stopped, steps: stopped_steps}} = Research.stop_run(scope_for(account), run.id)
    assert Enum.map(stopped_steps, & &1.number) == Enum.to_list(1..8)

    assert {:ok, %Run{status: :running, steps: resumed_steps}} = Research.resume_run(scope_for(account), run.id)
    assert Enum.map(resumed_steps, & &1.number) == Enum.to_list(1..8)
    assert_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
  end

  test "a run that is already stopped can't be stopped again and stays stopped" do
    account = insert(:account)
    run = insert(:run, account: account, status: :stopped, steps: build_run_steps(%{1 => :done}))

    assert {:error, :not_running} = Research.stop_run(scope_for(account), run.id)
    assert Repo.reload!(run).status == :stopped
  end

  test "resuming a failed run enqueues the first Step that isn't done and doesn't rerun the done ones" do
    account = insert(:account)
    steps = build_run_steps(%{1 => :done, 2 => :done, 3 => :failed})
    run = insert(:run, account: account, status: :failed, steps: steps)

    assert {:ok, %Run{status: :running}} = Research.resume_run(scope_for(account), run.id)

    assert_enqueued(worker: FetchVolumes, args: %{run_id: run.id})
    refute_enqueued(worker: GenerateSeeds)
    refute_enqueued(worker: ExpandPhrases)
    assert step_statuses(run) == [:done, :done, :waiting, :waiting, :waiting, :waiting, :waiting, :waiting]
  end

  test "resuming a stopped run enqueues the Step that was running" do
    account = insert(:account)
    run = insert(:run, account: account, status: :stopped, steps: build_run_steps(%{1 => :done, 2 => :running}))

    assert {:ok, %Run{status: :running}} = Research.resume_run(scope_for(account), run.id)

    assert_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
    refute_enqueued(worker: GenerateSeeds)
  end

  test "resuming a run whose Step 8 failed doesn't retry it and awaits a choice" do
    account = insert(:account)
    run = insert(:run, account: account, status: :failed, steps: build_run_steps(Map.put(done_through(7), 8, :failed)))

    assert {:ok, %Run{status: :awaiting_choice}} = Research.resume_run(scope_for(account), run.id)

    assert all_enqueued() == []
    assert %RunStep{status: :waiting, error: nil} = Repo.get_by!(RunStep, run_id: run.id, number: 8)
  end

  test "resuming a run stopped while Step 8 was running enqueues the brief writer again" do
    account = insert(:account)
    run = insert(:run, account: account, status: :stopped, steps: build_run_steps(Map.put(done_through(7), 8, :running)))

    assert {:ok, %Run{status: :running}} = Research.resume_run(scope_for(account), run.id)

    assert_enqueued(worker: WriteBrief, args: %{run_id: run.id})
    assert %RunStep{status: :queued, started_at: nil} = Repo.get_by!(RunStep, run_id: run.id, number: 8)
  end

  test "resuming a run stopped before its queued Step 8 started enqueues the brief writer" do
    account = insert(:account)
    run = insert(:run, account: account, status: :stopped, steps: build_run_steps(Map.put(done_through(7), 8, :queued)))

    assert {:ok, %Run{status: :running}} = Research.resume_run(scope_for(account), run.id)

    assert [%Oban.Job{worker: "Dirmoon.Workers.WriteBrief"}] = all_enqueued(queue: :pipeline)
    assert Repo.get_by!(RunStep, run_id: run.id, number: 8).status == :queued
  end

  test "stopping a run keeps its queued Step queued" do
    account = insert(:account)
    run = insert(:run, account: account, status: :running, steps: build_run_steps(Map.put(done_through(7), 8, :queued)))

    {:ok, _run} = Research.stop_run(scope_for(account), run.id)

    assert Repo.get_by!(RunStep, run_id: run.id, number: 8).status == :queued
  end

  test "resuming a stopped run whose Step 8 was never started enqueues nothing and awaits a choice" do
    account = insert(:account)
    run = insert(:run, account: account, status: :stopped, steps: build_run_steps(done_through(7)))

    {:ok, _run} = Research.resume_run(scope_for(account), run.id)

    assert all_enqueued() == []
    assert Repo.reload!(run).status == :awaiting_choice
  end

  test "a run awaiting a choice can't be resumed" do
    account = insert(:account)
    run = insert(:run, account: account, status: :awaiting_choice, steps: build_run_steps(done_through(7)))

    assert {:error, :not_resumable} = Research.resume_run(scope_for(account), run.id)
    assert all_enqueued() == []
  end

  test "a running run can't be resumed" do
    account = insert(:account)
    run = insert(:run, account: account, status: :running, steps: build_run_steps(%{1 => :running}))

    assert {:error, :not_resumable} = Research.resume_run(scope_for(account), run.id)
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a run's API Cost is the sum of its recorded request costs" do
    run = insert(:run)
    insert(:api_request, run: run, cost: Decimal.new("0.075"))
    insert(:api_request, run: run, cost: Decimal.new("0.0025"))
    insert(:api_request, cost: Decimal.new("9"))

    assert Decimal.equal?(Research.run_cost(run), Decimal.new("0.0775"))
  end

  test "a run with no recorded requests costs nothing" do
    run = insert(:run)

    assert Decimal.equal?(Research.run_cost(run), Decimal.new(0))
  end

  test "getting a run returns it with its Steps in order" do
    account = insert(:account)
    run = insert(:run, account: account, steps: build_run_steps(%{1 => :done}))

    assert %Run{steps: steps} = Research.get_run(scope_for(account), run.id)
    assert Enum.map(steps, & &1.number) == Enum.to_list(1..8)
  end

  test "a run in another Account is not found" do
    run = insert(:run, steps: build_run_steps())

    assert Research.get_run(scope_for(insert(:account)), run.id) == nil
  end

  test "a malformed run id is not found" do
    assert Research.get_run(scope_for(insert(:account)), "not-an-id") == nil
  end

  test "a run id beyond the database's id range, or below it, is not found" do
    scope = scope_for(insert(:account))

    assert Research.get_run(scope, "99999999999999999999999") == nil
    assert Research.get_run(scope, "9223372036854775808") == nil
    assert Research.get_run(scope, "0") == nil
    assert Research.get_run(scope, "-1") == nil
    assert {:error, :not_found} = Research.stop_run(scope, "99999999999999999999999")
  end

  test "stopping a run in another Account is not found and leaves it running" do
    run = insert(:run, status: :running, steps: build_run_steps(%{1 => :running}))

    assert {:error, :not_found} = Research.stop_run(scope_for(insert(:account)), run.id)
    assert Repo.reload!(run).status == :running
  end

  test "resuming a run in another Account is not found and changes nothing" do
    run = insert(:run, status: :failed, steps: build_run_steps(%{1 => :failed}))

    assert {:error, :not_found} = Research.resume_run(scope_for(insert(:account)), run.id)
    assert Repo.reload!(run).status == :failed
    assert hd(step_statuses(run)) == :failed
    refute_enqueued(worker: GenerateSeeds)
  end

  test "listing runs returns the Account's runs newest first" do
    account = insert(:account)
    older = insert(:run, account: account, inserted_at: ~U[2026-11-01 10:00:00Z])
    newer = insert(:run, account: account, inserted_at: ~U[2026-11-20 10:00:00Z])
    insert(:run)

    assert account |> scope_for() |> Research.list_runs() |> Enum.map(& &1.id) == [newer.id, older.id]
  end

  test "listing runs with a count returns only that many of the Account's newest runs" do
    account = insert(:account)
    older = insert(:run, account: account, inserted_at: ~U[2026-11-01 10:00:00Z])
    newer = insert(:run, account: account, inserted_at: ~U[2026-11-20 10:00:00Z])
    newest = insert(:run, account: account, inserted_at: ~U[2026-11-21 10:00:00Z])
    insert(:run, inserted_at: ~U[2026-11-22 10:00:00Z])

    listed = account |> scope_for() |> Research.list_runs(2)

    assert Enum.map(listed, & &1.id) == [newest.id, newer.id]
    refute older.id in Enum.map(listed, & &1.id)
    assert Enum.all?(listed, &is_list(&1.steps))
  end

  test "subscribers to a run are told about progress" do
    run = insert(:run)
    :ok = Research.subscribe(run)

    :ok = Research.broadcast_progress(run, %{checked: 3, total: 30})

    assert_receive {:run_progress, run_id, %{checked: 3, total: 30}}
    assert run_id == run.id
  end

  test "progress broadcast by run id reaches the run's subscribers" do
    run = insert(:run)
    :ok = Research.subscribe(run)

    :ok = Research.broadcast_progress(run.id, %{checked: 1, total: 2})

    assert_receive {:run_progress, run_id, %{checked: 1, total: 2}}
    assert run_id == run.id
  end

  test "a running Step's reported progress is stored on its row and its subscribers are told" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
    :ok = Research.subscribe(run)

    :ok = Research.report_progress(run, 2, %{done: 3, total: 40})

    assert %RunStep{progress: %{"done" => 3, "total" => 40} = progress} = run_step(run, 2)
    refute Map.has_key?(progress, "place")
    assert_receive {:step_progress, run_id, 2}
    assert run_id == run.id
  end

  test "progress climbing within a second isn't stored again, but the last item always is" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
    :ok = Research.report_progress(run, 2, %{done: 3, total: 40})
    :ok = Research.subscribe(run)

    :ok = Research.report_progress(run, 2, %{done: 4, total: 40})

    assert %RunStep{progress: %{"done" => 3}} = run_step(run, 2)
    refute_receive {:step_progress, _run_id, _step_number}

    :ok = Research.report_progress(run, 2, %{done: 40, total: 40})

    assert %RunStep{progress: %{"done" => 40}} = run_step(run, 2)
  end

  test "progress climbing after a second is stored" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
    :ok = Research.report_progress(run, 2, %{done: 3, total: 40})
    step = run_step(run, 2)
    step |> Ecto.Changeset.change(updated_at: DateTime.shift(step.updated_at, second: -2)) |> Repo.update!()

    :ok = Research.report_progress(run, 2, %{done: 4, total: 40})

    assert %RunStep{progress: %{"done" => 4}} = run_step(run, 2)
  end

  test "lower progress, as a retried attempt replays its first items, never replaces what is stored" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :running}))
    :ok = Research.report_progress(run, 2, %{done: 30, total: 40})
    step = run_step(run, 2)
    step |> Ecto.Changeset.change(updated_at: DateTime.shift(step.updated_at, second: -2)) |> Repo.update!()

    :ok = Research.report_progress(run, 2, %{done: 5, total: 40})

    assert %RunStep{progress: %{"done" => 30}} = run_step(run, 2)
  end

  test "a new total or a new place is stored at once" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :running}))
    :ok = Research.report_progress(run, 3, %{done: 10, total: 40, place: "country"})

    :ok = Research.report_progress(run, 3, %{done: 10, total: 38, place: "country"})
    assert %RunStep{progress: %{"total" => 38}} = run_step(run, 3)

    :ok = Research.report_progress(run, 3, %{done: 2, total: 38, place: "city"})
    assert %RunStep{progress: %{"done" => 2, "place" => "city"}} = run_step(run, 3)
  end

  test "the size of one long call is stored once, without a count of done items" do
    run = insert(:run, steps: build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :running}))

    :ok = Research.report_progress(run, 4, %{total: 412})
    :ok = Research.report_progress(run, 4, %{total: 412})

    assert %RunStep{progress: %{"total" => 412} = progress} = run_step(run, 4)
    refute Map.has_key?(progress, "done")
  end

  test "progress of a Step that isn't running is not stored and tells nobody" do
    run = insert(:run, status: :stopped, steps: build_run_steps(%{1 => :done, 2 => :waiting}))
    :ok = Research.subscribe(run)

    :ok = Research.report_progress(run, 2, %{done: 3, total: 40})

    assert %RunStep{progress: nil} = run_step(run, 2)
    refute_receive {:step_progress, _run_id, _step_number}
  end

  test "a Step's usual time is the median of its latest finished runs, whatever Account they belong to" do
    Enum.each([100, 140, 120], &done_step_taking(4, &1))
    done_step_taking(5, 999)
    failed = done_step_taking(4, 999)
    failed |> Ecto.Changeset.change(status: :failed) |> Repo.update!()

    assert Research.typical_step_seconds(4) == 120
  end

  test "a Step's usual time looks only at its latest twenty runs" do
    Enum.each(1..20, fn _number -> done_step_taking(4, 60) end)
    done_step_taking(4, 600, DateTime.shift(DateTime.utc_now(:second), day: -1))

    assert Research.typical_step_seconds(4) == 60
  end

  test "a Step that never finished before has no usual time, and one that took no time counts as a second" do
    assert Research.typical_step_seconds(6) == nil

    done_step_taking(7, 0)
    assert Research.typical_step_seconds(7) == 1
  end

  test "the form's changeset of a new run starts empty, with the Account set" do
    scope = scope_for(insert(:account))

    changeset = Research.change_run(scope)

    assert changeset.changes == %{}
    assert Ecto.Changeset.get_field(changeset, :account_id) == scope.account.id
  end

  test "an Existing Site run whose domain is only a scheme is rejected with an error on the domain" do
    scope = scope_for(insert(:account))
    attrs = Map.merge(valid_run_attrs(), %{"mode" => "existing_site", "domain" => "https://"})

    assert {:error, changeset} = Research.start_run(scope, attrs)

    assert %{domain: ["can't be blank"]} = errors_on(changeset)
  end

  test "a run in a country not in the stored countries is rejected with an error on the country" do
    scope = scope_for(insert(:account))

    assert {:error, changeset} = Research.start_run(scope, %{valid_run_attrs() | "country_code" => "T-unknown"})

    assert %{country_code: ["is not available"]} = errors_on(changeset)
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a run in a language not in the stored languages is rejected with an error on the language" do
    scope = scope_for(insert(:account))

    assert {:error, changeset} = Research.start_run(scope, %{valid_run_attrs() | "language_code" => "x-unknown"})

    assert %{language_code: ["is not available"]} = errors_on(changeset)
    refute_enqueued(worker: GenerateSeeds)
  end

  test "a run without a language is rejected with an error on the language" do
    scope = scope_for(insert(:account))

    assert {:error, changeset} = Research.start_run(scope, %{valid_run_attrs() | "language_code" => ""})

    assert %{language_code: ["can't be blank"]} = errors_on(changeset)
  end

  test "a whole-world run is refused with a plain error while the country its first pages are read from isn't stored" do
    scope = scope_for(insert(:account))

    assert {:error, changeset} = Research.start_run(scope, %{valid_run_attrs() | "country_code" => ""})

    assert %{country_code: [message]} = errors_on(changeset)
    assert message =~ "can't be the whole world now"
    assert message =~ Markets.first_page_country_code()
    assert Repo.aggregate(Run, :count) == 0
  end

  test "a running run is running" do
    run = insert(:run, status: :running)

    assert Research.running?(run)
  end

  test "a run stopped since it was loaded is not running" do
    run = insert(:run, status: :running)

    Run
    |> from(as: :run)
    |> where([run: stored_run], stored_run.id == ^run.id)
    |> Repo.update_all(set: [status: :stopped])

    refute Research.running?(run)
  end

  test "a step's stored output is read for the run" do
    run = insert(:run, steps: build_run_steps(%{1 => :done}, %{1 => %{"seeds" => ["hotel dla psów"]}}))
    insert(:run, steps: build_run_steps(%{1 => :done}, %{1 => %{"seeds" => ["cudza fraza"]}}))

    assert {:ok, %{"seeds" => ["hotel dla psów"]}} = Research.step_output(run, 1)
  end

  test "a step without output has no output to read" do
    run = insert(:run, steps: build_run_steps(%{1 => :done}, %{1 => %{"seeds" => ["hotel dla psów"]}}))

    assert :error = Research.step_output(run, 2)
  end

  test "a resolved city location is stored on the run" do
    run = insert(:run, city: "Gdańsk")

    assert {:ok, %Run{city_location_code: 1_000_123}} = Research.put_city_location(run, 1_000_123)
    assert %Run{city_location_code: 1_000_123} = Repo.get!(Run, run.id)
  end

  test "the city location can't be set from the run form" do
    scope = scope_for(insert(:account))

    {:ok, run} = Research.start_run(scope, Map.put(valid_run_attrs(), "city_location_code", "1000123"))

    assert run.city_location_code == nil
  end

  test "locking a run inside a transaction returns that run as stored" do
    run = insert(:run, status: :awaiting_choice)

    assert {:ok, %Run{id: run_id, status: :awaiting_choice}} =
             Repo.transact(fn -> {:ok, Research.lock_run!(run.id)} end)

    assert run_id == run.id
  end

  test "locking a run that no longer exists raises" do
    run = insert(:run)
    Repo.delete!(run)

    assert_raise Ecto.NoResultsError, fn ->
      Repo.transact(fn -> {:ok, Research.lock_run!(run.id)} end)
    end
  end

  test "a running run is not idle" do
    run = insert(:run, status: :running, steps: build_run_steps(Map.put(done_through(7), 8, :running)))

    refute Research.idle?(run)
  end

  test "a stopped run with a queued Step is not idle" do
    run = insert(:run, status: :stopped, steps: build_run_steps(Map.put(done_through(7), 8, :queued)))

    refute Research.idle?(run)
  end

  test "a stopped run whose Steps are all finished or waiting is idle" do
    run = insert(:run, status: :stopped, steps: build_run_steps(%{1 => :done, 2 => :skipped}))

    assert Research.idle?(run)
  end

  test "a run awaiting a choice is idle" do
    run = insert(:run, status: :awaiting_choice, steps: build_run_steps(done_through(7)))

    assert Research.idle?(run)
  end

  test "a run whose Brief is written and that awaits a choice is idle" do
    run = insert(:run, status: :awaiting_choice, steps: build_run_steps(done_through(8)))

    assert Research.idle?(run)
  end

  test "starting a research with one research left starts the run and records the Allowance it spent" do
    account = insert(:account, unpaid_access: false)
    allowance = insert(:allowance, account: account, researches: 1)

    assert {:ok, run} = Research.start_run(scope_for(account), valid_run_attrs())

    assert Repo.reload!(run).allowance_id == allowance.id
    assert_enqueued(worker: GenerateSeeds, args: %{run_id: run.id})
  end

  test "starting a research with no research left starts nothing and records no paid request" do
    account = insert(:account, unpaid_access: false)

    assert Research.start_run(scope_for(account), valid_run_attrs(), ledger_entries: [draft_entry()]) ==
             {:error, :no_researches_left}

    assert Repo.aggregate(Run, :count) == 0
    assert Repo.aggregate(ApiRequest, :count) == 0
    refute_enqueued(worker: GenerateSeeds)
  end

  test "starting a research spends from the Bundle that ends soonest" do
    account = insert(:account, unpaid_access: false)
    insert(:bundle_allowance, account: account, valid_from: days_from_now(-30), valid_until: days_from_now(100))

    ending_sooner =
      insert(:bundle_allowance, account: account, valid_from: days_from_now(-5), valid_until: days_from_now(20))

    assert {:ok, run} = Research.start_run(scope_for(account), valid_run_attrs())

    assert Repo.reload!(run).allowance_id == ending_sooner.id
  end

  test "starting a research spends what ends soonest: a Single Research before a Bundle that ends later" do
    account = insert(:account, unpaid_access: false)
    single = insert(:allowance, account: account, source: :single_research, valid_until: days_from_now(30))
    insert(:bundle_allowance, account: account, valid_until: days_from_now(100))

    assert {:ok, run} = Research.start_run(scope_for(account), valid_run_attrs())

    assert Repo.reload!(run).allowance_id == single.id
  end

  test "starting a research with a Bundle whose researches are all spent is refused with no researches left" do
    account = insert(:account, unpaid_access: false)
    bundle = insert(:bundle_allowance, account: account, researches: 2)
    insert_list(2, :run, account: account, allowance: bundle)

    assert Research.start_run(scope_for(account), valid_run_attrs()) == {:error, :no_researches_left}
    assert Repo.aggregate(Run, :count) == 2
  end

  test "starting a research never spends another Account's Bundle" do
    account = insert(:account, unpaid_access: false)
    insert(:bundle_allowance, account: insert(:account, unpaid_access: false))

    assert Research.start_run(scope_for(account), valid_run_attrs()) == {:error, :no_researches_left}
  end

  test "starting a research with Unpaid Access starts the run and records no Allowance" do
    account = insert(:account, unpaid_access: true)

    assert {:ok, run} = Research.start_run(scope_for(account), valid_run_attrs())

    assert Repo.reload!(run).allowance_id == nil
  end

  test "an allowance id sent in the form's params is never stored on the run" do
    account = insert(:account, unpaid_access: true)
    other_allowance = insert(:allowance, researches: 1)

    {:ok, run} = Research.start_run(scope_for(account), Map.put(valid_run_attrs(), "allowance_id", other_allowance.id))

    assert Repo.reload!(run).allowance_id == nil
  end

  test "a rejected research spends nothing and shows its errors, even with no research left" do
    paying = insert(:account, unpaid_access: false)
    insert(:allowance, account: paying, researches: 1)
    used_up = insert(:account, unpaid_access: false)
    blank = %{valid_run_attrs() | "description" => "  "}

    assert {:error, %Ecto.Changeset{} = changeset} = Research.start_run(scope_for(paying), blank)
    assert %{description: ["can't be blank"]} = errors_on(changeset)
    assert Billing.researches_left(scope_for(paying)) == 1

    assert {:error, %Ecto.Changeset{} = changeset} = Research.start_run(scope_for(used_up), blank)
    assert %{description: ["can't be blank"]} = errors_on(changeset)
  end

  test "the last research left starts one run: a second start right after it is refused" do
    account = insert(:account, unpaid_access: false)
    insert(:allowance, account: account, researches: 1)
    scope = scope_for(account)

    assert {:ok, run} = Research.start_run(scope, valid_run_attrs())
    assert Research.start_run(scope, valid_run_attrs()) == {:error, :no_researches_left}

    assert Run |> Repo.all() |> Enum.map(& &1.id) == [run.id]
  end

  defp days_from_now(days), do: :second |> DateTime.utc_now() |> DateTime.shift(day: days)

  defp shared_market_rows do
    Map.new(["keywords", "keyword_metrics", "serp_snapshots"], fn table ->
      %Postgrex.Result{rows: rows} = Repo.query!("SELECT row_to_json(shared)::text FROM #{table} AS shared ORDER BY id")
      {table, rows}
    end)
  end

  defp draft_entry do
    %{
      service: "llm",
      operation: "describe_site",
      request: %{task: "describe_site", prompt: "Opisz stronę."},
      response: %{"description" => "Kancelaria notarialna w centrum miasta."},
      cost: Decimal.new("0.004")
    }
  end

  defp scope_for(account) do
    Scope.for_user(build(:user), account)
  end

  defp valid_run_attrs do
    country = insert(:market_country)
    language = insert(:market_language)

    %{
      "description" => "Kancelaria adwokacka w Gdańsku, prawo rodzinne i karne",
      "mode" => "new_idea",
      "country_code" => country.country_code,
      "language_code" => language.language_code,
      "city" => "Gdańsk",
      "domain" => ""
    }
  end

  defp done_through(last_number) do
    Map.new(1..last_number, &{&1, :done})
  end

  defp done_step_taking(number, seconds, finished_at \\ DateTime.utc_now(:second)) do
    run = insert(:run, account: insert(:account), status: :awaiting_choice, steps: build_run_steps(%{number => :done}))

    run
    |> run_step(number)
    |> Ecto.Changeset.change(started_at: DateTime.shift(finished_at, second: -seconds), finished_at: finished_at)
    |> Repo.update!()
  end

  defp run_step(run, number), do: Repo.get_by!(RunStep, run_id: run.id, number: number)

  defp step_statuses(run) do
    RunStep
    |> from(as: :run_step)
    |> where([run_step: run_step], run_step.run_id == ^run.id)
    |> order_by([run_step: run_step], asc: run_step.number)
    |> select([run_step: run_step], run_step.status)
    |> Repo.all()
  end
end
