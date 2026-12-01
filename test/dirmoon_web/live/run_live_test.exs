defmodule DirmoonWeb.RunLiveTest do
  use DirmoonWeb.ConnCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Phoenix.LiveViewTest

  alias Dirmoon.Phrases.Rejection
  alias Dirmoon.PlainFailure
  alias Dirmoon.Repo
  alias Dirmoon.Research
  alias Dirmoon.Research.ApiRequest
  alias Dirmoon.Research.Ledger
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias Dirmoon.SiteScans
  alias Dirmoon.Workers.CheckCompetition
  alias Dirmoon.Workers.ExpandPhrases
  alias Dirmoon.Workers.FailOrphanedWork
  alias DirmoonWeb.StepProgress

  @brief_word ~r/\bbriefs?\b/i

  test "an existing site run shows its seven Steps with their number, name, result and status, and Step 8 is not shown",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    steps =
      %{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :running, 6 => :skipped}
      |> build_run_steps()
      |> Enum.map(&put_result(&1, 1, "A dozen seed phrases and questions"))

    run = insert(:run, account: scope.account, mode: :existing_site, domain: "strona-testowa.example", steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-steps #step-1", "01")
    assert has_element?(view, "#step-7", "07")
    assert has_element?(view, "#step-1", "Starting ideas")
    assert has_element?(view, "#step-1", "A dozen seed phrases and questions")
    assert has_element?(view, "#step-1-status", "Done")
    assert has_element?(view, "#step-5-status", "In progress")
    assert has_element?(view, "#step-6-status", "Skipped")
    assert has_element?(view, "#step-7-status", "Waiting")
    assert has_element?(view, "#run-steps > li:last-child#step-7")
    refute has_element?(view, "#step-8")
    refute has_element?(view, "#step-9")
  end

  test "the progress screen says the first 10 results Google shows, never the unexplained short form", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for running <- [2, 5, 7] do
      run = insert(:run, account: scope.account, steps: build_run_steps(running_step(running)))

      {:ok, view, html} = live(conn, ~p"/app/runs/#{run}")

      assert html =~ "first 10 results"
      refute render(view) =~ "first page"
    end
  end

  test "a new idea run never shows the site step: six Steps numbered 01 to 06 with no gap", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :done, 6 => :skipped, 7 => :running})
    run = insert(:run, account: scope.account, steps: steps)

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-6")
    assert has_element?(view, "#step-7", "06")
    assert has_element?(view, "#run-steps > li:last-child#step-7")
    assert view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#run-steps > li") |> Enum.count() == 6
    assert has_element?(view, "#run-detail", "step 06")
    refute html =~ "Where your site shows up"
    refute html =~ "New idea, no site yet"
  end

  test "a failed Step after the hidden one is named by the number its row shows", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :done, 6 => :skipped, 7 => :failed})
    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-7", "06")
    assert has_element?(view, "#run-failure", "Step 6 didn't finish.")
    assert has_element?(view, "#run-status-line", "Step 6 didn't finish. You can resume it.")
  end

  test "a new idea run stopped after the hidden step says where it will start by the shown number", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = build_run_steps(%{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :done, 6 => :skipped})
    run = insert(:run, account: scope.account, status: :stopped, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail", "Resume and I'll start from step 6.")
  end

  test "before they run, the seven Steps of an existing site run say in plain words what each one does", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run,
        account: scope.account,
        mode: :existing_site,
        domain: "strona-testowa.example",
        status: :stopped,
        steps: build_run_steps(%{})
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    steps = [
      {"Starting ideas", "I guess what customers might type into Google, and the questions they ask"},
      {"Real searches", "I look up what people really type into Google, starting from those ideas"},
      {"How often people search",
       "How many times a month people type each search, and what businesses pay Google for one ad click"},
      {"What people look for",
       "I leave out searches that aren't about the business and put the rest together by what people look for"},
      {"Google's first 10 results", "Who is in the first 10 results Google shows for the searches people type most"},
      {"Where your site shows up", "Where your site already shows up on Google"},
      {"Which ones to go for",
       "For everything people look for, I check two things: do enough people search for it, and can you get into the first 10 results Google shows"}
    ]

    for {{name, description}, number} <- Enum.with_index(steps, 1) do
      assert has_element?(view, "#step-#{number}", name)
      assert has_element?(view, "#step-#{number}", description)
    end
  end

  test "a finished Step 4 counts its topics and only the searches read and left out, whatever line it stored", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = Enum.map(build_run_steps(running_step(5)), &put_result(&1, 4, "19 topics, 2605 searches left out"))
    run = insert(:run, account: scope.account, steps: steps)
    insert_list(2, :niche, run: run)
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: "Looks for a named roastery.")
    insert(:run_phrase, run: run, status: :rejected, rejection_reason: Rejection.beyond_limit())

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-4-summary", "Found 2, left out 1 search")
    refute has_element?(view, "#step-4", "2605")
  end

  test "while Step 4 runs the panel shows only the step, what it involves and its bar, no list of searches", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    started_at = DateTime.shift(DateTime.utc_now(:second), second: -20)
    steps = Enum.map(build_run_steps(running_step(4)), &put_started_at(&1, 4, started_at))
    run = insert(:run, account: scope.account, steps: steps)

    competitor =
      insert(:run_phrase, run: run, phrase: insert(:phrase, phrase: unique_phrase_text("pret subscription uk")))

    :ok = Research.report_progress(run, 4, %{total: 1})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail", "step 04 · What people look for")
    assert has_element?(view, "#step-4-activity")
    assert has_element?(view, "#step-4-progress[role=progressbar]")
    assert has_element?(view, "#step-4-timer")
    refute has_element?(view, "#step-4-count")
    refute has_element?(view, "#found-niches")
    refute has_element?(view, "[id^=top-phrase]")
    refute render(view) =~ competitor.phrase.phrase
  end

  test "once Step 4 is done the panel lists the topics found with their number of searches, as plain text", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    beans = insert(:niche, run: run, name: "Coffee beans", position: 1)
    Enum.each(1..2, fn _number -> insert(:run_phrase, run: run, niche: beans) end)
    gifts = insert(:niche, run: run, name: "Coffee gifts", position: 2)
    insert(:run_phrase, run: run, niche: gifts)
    rejected = insert(:niche, run: run, name: "Dropped topic", status: :rejected, position: 3)
    insert(:run_phrase, run: run, niche: rejected)
    empty = insert(:niche, run: run, name: "Emptied topic", position: 4)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail", "What people look for")
    assert has_element?(view, "#found-niche-#{beans.id}", "Coffee beans")
    assert has_element?(view, "#found-niche-#{beans.id}", "2 searches")
    assert has_element?(view, "#found-niche-#{gifts.id}", "1 search")
    refute has_element?(view, "#found-niche-#{rejected.id}")
    refute has_element?(view, "#found-niche-#{empty.id}")
    refute has_element?(view, "#found-niches a")
    assert has_element?(view, "#checked-phrases")
  end

  test "the number of searches under each one is read again when Step 5 finishes", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = Enum.map(build_run_steps(running_step(5)), &put_finished_at(&1, 4))
    run = insert(:run, account: scope.account, steps: steps)
    niche = insert(:niche, run: run, name: "Coffee beans")
    [_kept, left_out] = Enum.map(1..2, fn _number -> insert(:run_phrase, run: run, niche: niche) end)
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    assert has_element?(view, "#found-niche-#{niche.id}", "2 searches")

    left_out |> Ecto.Changeset.change(status: :rejected, cluster_id: nil) |> Repo.update!()
    Research.broadcast_run_updated(run)
    assert has_element?(view, "#found-niche-#{niche.id}", "2 searches")

    finish_step(run, 5, "1 of 2 searches checked")
    step = Repo.get_by!(RunStep, run_id: run.id, number: 7)
    step |> RunStep.start_changeset() |> Repo.update!()
    Research.broadcast_run_updated(run)

    assert has_element?(view, "#found-niche-#{niche.id}", "1 search")
  end

  test "the topics appear as soon as Step 4 finishes while the screen is open", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(4)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    refute has_element?(view, "#found-niches")

    niche = insert(:niche, run: run, name: "Coffee beans")
    insert(:run_phrase, run: run, niche: niche)
    finish_step(run, 4, "1 topic")
    step = Repo.get_by!(RunStep, run_id: run.id, number: 5)
    step |> RunStep.start_changeset() |> Repo.update!()
    Research.broadcast_run_updated(run)

    assert has_element?(view, "#found-niche-#{niche.id}", "Coffee beans")
  end

  test "a queued Step shows as waiting", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    statuses = 1..6 |> Map.new(&{&1, :done}) |> Map.put(7, :queued)
    run = insert(:run, account: scope.account, status: :running, steps: build_run_steps(statuses))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-7-status", "Waiting")
  end

  test "a Step that finishes while the screen is open updates its row without a reload", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    finish_step(run, 1, "Seed phrases ready to expand")
    Research.broadcast_run_updated(run)

    assert has_element?(view, "#step-1", "Seed phrases ready to expand")
    assert has_element?(view, "#step-1-status", "Done")
  end

  test "progress of Step 5 shows how many Phrases are checked and a progress bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    :ok = Research.report_progress(run, 5, %{done: 6, total: 24})

    assert has_element?(view, "#run-detail", "6 of 24 searches checked")
    assert has_element?(view, "#step-5-progress[role=progressbar][aria-valuenow='6'][aria-valuemax='24']")
  end

  test "the latest checked Phrases show who holds the top 10, coloured by verdict", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    weak_phrase = insert(:phrase, phrase: unique_phrase_text("wynajem łodzi bez patentu"))
    strong_phrase = insert(:phrase, phrase: unique_phrase_text("wynajem łodzi cennik"))

    Research.broadcast_progress(
      run,
      progress(weak_phrase, %{checked: 1, holders: "guides and blogs, forums", verdict: :weak})
    )

    Research.broadcast_progress(
      run,
      progress(strong_phrase, %{checked: 2, holders: "businesses like yours", verdict: :strong})
    )

    assert has_element?(view, "#checked-phrases [data-verdict=weak]", weak_phrase.phrase)
    assert has_element?(view, "#checked-phrases [data-verdict=weak] .text-app-good", "guides and blogs, forums")
    assert has_element?(view, "#checked-phrases [data-verdict=strong] .text-app-warn", "businesses like yours")
  end

  test "only the eight latest checked Phrases are listed, newest first", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    phrases = Enum.map(1..10, fn _number -> insert(:phrase, phrase: unique_phrase_text("łódź motorowa") <> " rejs") end)

    phrases
    |> Enum.with_index(1)
    |> Enum.each(fn {phrase, checked} ->
      Research.broadcast_progress(run, progress(phrase, %{checked: checked, total: 10}))
    end)

    entries = view |> render() |> LazyHTML.from_document() |> LazyHTML.query("#checked-phrases [data-verdict]")

    assert Enum.count(entries) == 8
    assert has_element?(view, "#checked-phrases li:first-child", Enum.at(phrases, 9).phrase)
    refute has_element?(view, "#checked-phrases", Enum.at(phrases, 0).phrase)
    refute has_element?(view, "#checked-phrases", Enum.at(phrases, 1).phrase)
  end

  test "phrases checked again after a resume each keep their own row", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    before_stop = insert(:phrase, phrase: unique_phrase_text("czarter jachtu"))
    after_resume = insert(:phrase, phrase: unique_phrase_text("czarter jachtu mazury"))

    Research.broadcast_progress(run, progress(before_stop, %{checked: 1}))
    Research.broadcast_progress(run, progress(after_resume, %{checked: 1}))

    assert has_element?(view, "#checked-phrase-#{before_stop.id}", before_stop.phrase)
    assert has_element?(view, "#checked-phrases li:first-child", after_resume.phrase)
  end

  test "a phrase checked twice is listed once, at the top", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    repeated = insert(:phrase, phrase: unique_phrase_text("czarter jachtu"))
    other = insert(:phrase, phrase: unique_phrase_text("czarter jachtu cena"))

    Research.broadcast_progress(run, progress(repeated, %{checked: 1}))
    Research.broadcast_progress(run, progress(other, %{checked: 2}))
    Research.broadcast_progress(run, progress(repeated, %{checked: 1}))

    entries =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#checked-phrases [data-verdict]")

    assert Enum.count(entries) == 2
    assert has_element?(view, "#checked-phrases li:first-child", repeated.phrase)
  end

  test "the running Step 5 row counts the checked phrases as they come", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-5-summary")
    assert has_element?(view, "#step-5-activity", "I'm reading the first 10 results Google shows for each search")
    assert has_element?(view, "#run-detail #step-5-activity")
    assert has_element?(view, "#run-detail #step-5-progress")
    refute has_element?(view, "#step-5 [role=progressbar]")

    :ok = Research.report_progress(run, 5, %{done: 4, total: 10})

    assert has_element?(view, "#step-5-count", "4 of 10 searches checked")
    refute has_element?(view, "#step-5-summary")
  end

  test "the status row shows the sentence built from the run's state", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(
             view,
             "#run-status-line",
             "I'm checking who is in the first 10 results Google shows for the searches people type most. When I'm done, you'll see the answer and your best chance."
           )

    refute has_element?(view, "#run-status-line", ~r/step \d/i)
  end

  test "the run screen shows no cost while the run records what its paid requests cost", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))
    paid_request = %{service: "data_for_seo", operation: "search_volume", request: %{"keywords" => ["rowery cargo"]}}

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}")
    {:ok, _response} = Ledger.fetch(run, paid_request, fn -> {:ok, %{"items" => []}, 0.05} end)
    send(view.pid, {:run_updated, run.id})

    assert [%ApiRequest{cost: cost}] = Repo.all_by(ApiRequest, run_id: run.id)
    assert Decimal.equal?(cost, Decimal.new("0.05"))
    assert Decimal.equal?(Research.run_cost(run), Decimal.new("0.05"))
    refute has_element?(view, "#run-cost")
    refute html =~ ~r/cost|\$/i
    refute render(view) =~ ~r/cost|\$/i
  end

  test "clicking stop stops the run and offers to resume it", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :done, 2 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    view |> element("#stop-run") |> render_click()

    assert Repo.reload!(run).status == :stopped
    assert has_element?(view, "#resume-run", "Resume")
    refute has_element?(view, "#stop-run")
  end

  test "clicking resume on a stopped run runs it again from the Step it stopped at", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :done, 2 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    view |> element("#stop-run") |> render_click()

    view |> element("#resume-run") |> render_click()

    assert Repo.reload!(run).status == :running
    assert_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
    assert has_element?(view, "#stop-run", "Stop")
    refute has_element?(view, "#resume-run")
  end

  test "when Step 7 finishes while the screen is open the User is taken to the results", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    statuses = 1..6 |> Map.new(&{&1, :done}) |> Map.put(7, :running)
    run = insert(:run, account: scope.account, steps: build_run_steps(statuses))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    finish_step(run, 7, "1 to go for, 1 harder, 1 to skip")
    run |> Ecto.Changeset.change(status: :awaiting_choice) |> Repo.update!()
    Research.broadcast_run_updated(run)

    assert_redirect(view, "/app/runs/#{run.id}/results")
  end

  test "opening a run that already awaits a choice shows a way to the results instead of redirecting", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    statuses = Map.new(1..7, &{&1, :done})
    run = insert(:run, account: scope.account, status: :awaiting_choice, steps: build_run_steps(statuses))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail #see-results[href='/app/runs/#{run.id}/results']", "See results")

    assert has_element?(
             view,
             "#run-status-line",
             "The answer is ready. Open the results."
           )

    assert has_element?(view, "#run-detail #run-done", "The research is done.")

    refute has_element?(view, "#stop-run")
    refute has_element?(view, "#resume-run")
  end

  test "a failed Step says in plain words that it didn't finish and how to carry on, never the service's message",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    service_message =
      "DataForSEO: Invalid Field: 'keywords'. Keyword text has invalid characters or symbols: 'starbucks reserve ™'."

    steps =
      %{1 => :done, 2 => :done, 3 => :failed}
      |> build_run_steps()
      |> Enum.map(&put_error(&1, 3, service_message))

    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-3-status", "Failed")
    assert has_element?(view, "#step-3-error", "This step didn't finish.")
    assert has_element?(view, "#run-failure", "Step 3 didn't finish.")

    assert has_element?(
             view,
             "#run-failure-next",
             "Resume and I'll carry on from this step; the finished steps aren't repeated."
           )

    refute has_element?(view, "#run-failure-reason")
    assert has_element?(view, "#resume-run", "Resume")
    assert has_element?(view, "#run-status-line", "Step 3 didn't finish. You can resume it.")

    for page <- [html, render(view)], provider_text <- ["DataForSEO", "Invalid Field", "starbucks reserve"] do
      refute page =~ provider_text
    end
  end

  @tag :capture_log
  test "a Step whose job a restart lost shows as failed with a plain reason, and resume runs it again", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = 1..4 |> Map.new(&{&1, :done}) |> Map.put(5, :running) |> build_run_steps()
    run = insert(:run, account: scope.account, steps: steps)

    %{run_id: run.id}
    |> CheckCompetition.new()
    |> Oban.insert!()
    |> Ecto.Changeset.change(state: "discarded", attempt: 3)
    |> Repo.update!()

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    assert has_element?(view, "#stop-run")

    assert :ok = perform_job(FailOrphanedWork, %{})

    reason = "The research was interrupted and couldn't finish this step. Try again."
    assert has_element?(view, "#step-5-status", "Failed")
    assert has_element?(view, "#step-5-error", reason)
    assert has_element?(view, "#run-failure-reason", reason)

    view |> element("#resume-run") |> render_click()

    assert_enqueued(worker: CheckCompetition, args: %{run_id: run.id}, state: "available")
    assert %{success: 1} = Oban.drain_queue(queue: :pipeline)
    assert %RunStep{status: :skipped, result: "No searches to check"} = Repo.get_by!(RunStep, run_id: run.id, number: 5)
  end

  test "an unfinished run has no link to half-collected results", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#show-phrases")
    refute has_element?(view, "a[href='/app/runs/#{run.id}/results']")
  end

  test "the top bar of a whole-world run says Whole world", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:whole_world_run,
        account: scope.account,
        description: "Kayak rental. Guided trips.",
        steps: build_run_steps(%{1 => :running})
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#app-context", "/ Kayak rental · Whole world")
  end

  test "the top bar names the run's description, country and city, with no hero on the screen", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run,
        account: scope.account,
        description: "Wypożyczalnia rowerów cargo. Dostawa pod drzwi.",
        city: "Toruń",
        steps: build_run_steps(%{1 => :running})
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#app-context", "/ Wypożyczalnia rowerów cargo · Toruń, Poland")
    assert has_element?(view, "#app-note", "New idea")
    assert has_element?(view, "#app-nav #nav-runs[aria-current=page]")
    assert has_element?(view, "#app-main #run #run-steps")
    assert has_element?(view, "#app-main #run #run-detail")
    refute has_element?(view, "#run-headline")
    refute has_element?(view, "#run-panel")
  end

  test "a run in another Account is not found and nothing of it is shown", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, steps: build_run_steps(%{1 => :running}))

    assert {:error, {:live_redirect, %{to: "/app/runs", flash: flash}}} = live(conn, ~p"/app/runs/#{run}")
    assert flash["error"] == "Research not found"
  end

  test "a malformed run id is not found", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    assert {:error, {:live_redirect, %{to: "/app/runs", flash: flash}}} = live(conn, "/app/runs/nie-ma-takiego")
    assert flash["error"] == "Research not found"
  end

  test "a signed-out visitor is sent to sign in", %{conn: conn} do
    run = insert(:run, steps: build_run_steps(%{1 => :running}))

    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/app/runs/#{run}")
  end

  test "a run stopped elsewhere shows as stopped after the update arrives", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :done, 2 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    {:ok, %Run{}} = Research.stop_run(scope, run.id)

    assert has_element?(view, "#run-status-line", "I stopped the research at step 2. You can resume it.")
  end

  test "a checked phrase broadcast for a Step other than Step 5 changes nothing on the screen", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(3)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    Research.broadcast_progress(run, progress(insert(:phrase), %{step: 3, checked: 2, total: 9}))

    assert has_element?(
             view,
             "#run-status-line",
             "I'm checking how many times a month people type each search and what businesses pay Google for one ad click."
           )

    refute has_element?(view, "#step-3-progress[aria-valuenow]")
  end

  test "progress of Step 5 with nothing to check shows an empty progress bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    :ok = Research.report_progress(run, 5, %{done: 0, total: 0})

    assert has_element?(view, "#step-5-progress[aria-valuemax='0'] > div[style='width: 0%']")
  end

  test "Step 2 shows under its row how many starting searches it has looked up, with a bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(2)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    :ok = Research.report_progress(run, 2, %{done: 20, total: 40})

    assert has_element?(view, "#step-2-count", "20 of 40 starting ideas looked up")
    assert has_element?(view, "#step-2-progress[role=progressbar][aria-valuenow='20'][aria-valuemax='40']")
    assert has_element?(view, "#step-2-progress > div[style='width: 50%']")
  end

  test "Step 3 says how many searches it has counted and in which place", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {run_attrs, place, words} <- [
          {%{country_name: "Poland"}, "country", "1,000 of 2,412 searches counted in Poland"},
          {%{city: "Gdańsk"}, "city", "1,000 of 2,412 searches counted in Gdańsk"},
          {%{}, "world", "1,000 of 2,412 searches counted worldwide"}
        ] do
      run = insert(:run, Map.merge(%{account: scope.account, steps: build_run_steps(running_step(3))}, run_attrs))
      :ok = Research.report_progress(run, 3, %{done: 1000, total: 2412, place: place})

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

      assert has_element?(view, "#step-3-count", words)
      assert has_element?(view, "#step-3-progress[aria-valuenow='1000'][aria-valuemax='2412']")
    end
  end

  test "the progress of a running Step is still there after a reload", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    :ok = Research.report_progress(run, 5, %{done: 12, total: 19})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-5-count", "12 of 19 searches checked")
    assert has_element?(view, "#step-5-progress[aria-valuenow='12'][aria-valuemax='19']")

    assert has_element?(
             view,
             "#run-status-line",
             "I'm checking who is in the first 10 results Google shows for the searches people type most (12 of 19)."
           )
  end

  test "Step 4 says how many searches people type, how long it usually takes and how long so far, with a bar filling against that time",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    Enum.each([100, 120, 140], &insert_done_step(4, &1))
    started_at = DateTime.shift(DateTime.utc_now(:second), second: -75)
    steps = Enum.map(build_run_steps(running_step(4)), &put_started_at(&1, 4, started_at))
    run = insert(:run, account: scope.account, steps: steps)
    :ok = Research.report_progress(run, 4, %{total: 412})

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-4-count")
    refute has_element?(view, "#step-4-summary")
    refute render(view) =~ ~r/\bsort/

    assert has_element?(
             view,
             ~s(#step-4-timer[phx-update="ignore"][data-typical-seconds="120"][data-started-at="#{DateTime.to_iso8601(started_at)}"]),
             ~r/usually about 2 min · 1 min 1\d s so far/
           )

    assert has_element?(view, "#step-4-progress[role=progressbar][aria-valuemax='100'][aria-valuenow^='6']")
    assert has_element?(view, "#run-detail #step-4-progress")
    assert has_element?(view, "#run-detail #step-4-activity")
    refute has_element?(view, "#step-4 [role=progressbar]")
    assert has_element?(view, "#step-4-progress [data-part=fill][style^='width: 6']")

    assert [hook] =
             view
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("#step-4-timer")
             |> LazyHTML.attribute("phx-hook")

    assert hook =~ "Elapsed"
  end

  test "a Step running past its usual time says so calmly and its bar holds short of full", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    insert_done_step(1, 30)
    started_at = DateTime.shift(DateTime.utc_now(:second), second: -75)
    steps = Enum.map(build_run_steps(%{1 => :running}), &put_started_at(&1, 1, started_at))
    run = insert(:run, account: scope.account, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-1-timer", ~r/taking longer than usual, still working · 1 min \d\d s so far/)
    assert has_element?(view, "#step-1-progress[aria-valuenow='95']")
  end

  test "a Step with no earlier run to go by shows a moving bar without a value and the time so far", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    started_at = DateTime.shift(DateTime.utc_now(:second), second: -5)
    steps = Enum.map(build_run_steps(%{1 => :running}), &put_started_at(&1, 1, started_at))
    run = insert(:run, account: scope.account, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-1-summary")
    assert has_element?(view, "#step-1-timer", " s so far")
    assert has_element?(view, "#step-1-progress[role=progressbar][aria-busy=true] .progress-sweep")
    refute has_element?(view, "#step-1-progress[aria-valuenow]")
  end

  test "a running Step lists what it involves, which the browser shows one after the other", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(4)))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    activities = StepProgress.activities(:filter_and_group)

    assert has_element?(
             view,
             ~s(#step-4-activity[phx-update="ignore"] [data-part=shown][aria-hidden=true]),
             hd(activities)
           )

    listed =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#step-4-activities li")
      |> Enum.map(&LazyHTML.text/1)

    assert listed == activities
  end

  test "a Step without a start time still shows a moving bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-1-progress .progress-sweep")
    refute has_element?(view, "#step-1-timer")
  end

  test "a stopped run whose Step is still marked running shows no bar and no timer", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    started_at = DateTime.shift(DateTime.utc_now(:second), second: -30)
    steps = Enum.map(build_run_steps(running_step(3)), &put_started_at(&1, 3, started_at))
    run = insert(:run, account: scope.account, steps: steps)
    :ok = Research.report_progress(run, 3, %{done: 10, total: 40, place: "country"})
    {:ok, %Run{}} = Research.stop_run(scope, run.id)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-3-progress")
    refute has_element?(view, "#step-3-timer")
    refute has_element?(view, "#step-3-summary", "10 of 40")
  end

  test "a Step that failed for good says why in plain words and that resuming won't help", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {number, reason} <- [
          {2, PlainFailure.step_reason(:no_seeds)},
          {2, PlainFailure.step_reason(:no_real_phrases)},
          {4, PlainFailure.step_reason(:nothing_to_sort)}
        ] do
      statuses = 1..(number - 1) |> Map.new(&{&1, :done}) |> Map.put(number, :failed)
      steps = statuses |> build_run_steps() |> Enum.map(&put_error(&1, number, reason))
      run = insert(:run, account: scope.account, status: :failed, steps: steps)

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

      assert has_element?(view, "#run-failure-reason", reason)
      assert has_element?(view, "#step-#{number}-error", reason)
      refute has_element?(view, "#run-failure-next")
      assert has_element?(view, "#run-status-line", "Step #{number} didn't finish.")
      refute has_element?(view, "#run-status-line", "You can resume it.")
      refute has_element?(view, "#resume-run")
      assert has_element?(view, ~s(#start-new-research[href="/app/research/new"]), "Start a new research")
    end
  end

  test "a resume sent anyway for a Step that failed for good runs that Step again without a crash", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    reason = PlainFailure.step_reason(:no_real_phrases)
    steps = %{1 => :done, 2 => :failed} |> build_run_steps() |> Enum.map(&put_error(&1, 2, reason))
    run = insert(:run, account: scope.account, status: :failed, steps: steps)
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    render_hook(view, "resume", %{})

    assert_enqueued(worker: ExpandPhrases, args: %{run_id: run.id})
    assert has_element?(view, "#stop-run")
    refute has_element?(view, "#start-new-research")
  end

  test "the sentences for a Step that failed for good say what happened and what to do", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    for {number, sentence} <- [
          {2,
           "I couldn't turn the description into searches Google can count. Resuming won't change that: start a new research and describe the business in other words."},
          {2,
           "Google has no searches for these ideas: people don't type them into Google. Resuming won't change that: start a new research and describe the business in other words."},
          {4,
           "None of the searches I found could be counted, so there is nothing to put together. Resuming won't change that: start a new research and describe the business in other words."}
        ] do
      statuses = 1..(number - 1) |> Map.new(&{&1, :done}) |> Map.put(number, :failed)
      steps = statuses |> build_run_steps() |> Enum.map(&put_error(&1, number, sentence))
      run = insert(:run, account: scope.account, status: :failed, steps: steps)

      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

      assert has_element?(view, "#run-failure-reason", sentence)
    end
  end

  test "a Step a paid service refused for dirmoon's account says it isn't the customer's doing and keeps Resume",
       %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    error = "Account refused by DataForSEO: Payment Required. (40200)"

    steps =
      1..4 |> Map.new(&{&1, :done}) |> Map.put(5, :failed) |> build_run_steps() |> Enum.map(&put_error(&1, 5, error))

    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    {:ok, view, html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-failure-reason", "dirmoon has a technical problem right now")
    assert has_element?(view, "#resume-run")
    refute has_element?(view, "#start-new-research")
    refute html =~ "DataForSEO"
    refute html =~ "Payment"
  end

  test "a Step whose searches couldn't be put under topics this time says so and offers to resume", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    reason = "I couldn't put the searches together this time. Resume and I'll try again."

    steps =
      1..3 |> Map.new(&{&1, :done}) |> Map.put(4, :failed) |> build_run_steps() |> Enum.map(&put_error(&1, 4, reason))

    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-failure-reason", reason)
    assert has_element?(view, "#run-failure-next")
    assert has_element?(view, "#run-status-line", "Step 4 didn't finish. You can resume it.")
    assert has_element?(view, "#resume-run")
    refute has_element?(view, "#start-new-research")
  end

  test "only the running Step shows progress", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    started_at = DateTime.utc_now(:second)
    steps = Enum.map(build_run_steps(%{1 => :done, 2 => :done}), &put_started_at(&1, 1, started_at))
    run = insert(:run, account: scope.account, status: :stopped, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-1-timer")
    refute has_element?(view, "[id$='-progress']")
  end

  test "a running run with no Step at work says it is working on the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(Map.new(1..7, &{&1, :done})))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail", "Working on the research")
  end

  test "a stored run whose Brief is written reads as done, without Step 8, and offers the results", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = build_run_steps(Map.new(1..8, &{&1, :done}))
    run = insert(:run, account: scope.account, status: :awaiting_choice, steps: steps)
    insert(:page, run: run, niche: insert(:niche, run: run), status: :ready)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-8")
    assert has_element?(view, "#run-detail #run-done", "The research is done.")
    assert has_element?(view, "#run-detail #see-results[href='/app/runs/#{run.id}/results']")
    refute has_element?(view, "a[href^='/app/pages']")
  end

  test "a stored run writing its Brief in Step 8 opens without Step 8 and says it works on the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps()
    run = insert(:run, account: scope.account, status: :running, steps: steps)
    insert(:page, run: run, niche: insert(:niche, run: run), status: :writing, brief: nil)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-8")
    assert has_element?(view, "#run-status-line", "I'm working on the research.")
    assert has_element?(view, "#run-detail", "Working on the research")
  end

  test "a stored run whose Step 8 failed opens without Step 8 and can be resumed", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :failed) |> build_run_steps()
    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    insert(:page,
      run: run,
      niche: insert(:niche, run: run),
      status: :failed,
      brief: nil,
      error: "The model did not answer"
    )

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#step-8")
    assert has_element?(view, "#run-status-line", "The research failed.")
    assert has_element?(view, "#resume-run")
  end

  test "a run whose Step 7 stored the old rating output still opens with its result line and a way to the results", %{
    conn: conn
  } do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    old_output = %{"niches" => 2, "worth" => 1, "weights" => %{"volume" => 0.4, "cpc" => 0.3, "weakness" => 0.3}}

    steps =
      1..7
      |> Map.new(&{&1, :done})
      |> build_run_steps(%{7 => old_output})
      |> Enum.map(&put_result(&1, 7, "2 topics rated, 1 worth going after"))

    run = insert(:run, account: scope.account, status: :awaiting_choice, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-7", "2 topics rated, 1 worth going after")
    assert has_element?(view, "#run-detail #see-results[href='/app/runs/#{run.id}/results']")
    refute has_element?(view, "#run-steps", "out of 10")
  end

  test "a run stopped after its last chained Step offers to finish the research", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, status: :stopped, steps: build_run_steps(Map.new(1..7, &{&1, :done})))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-detail", "Resume and I'll finish the research.")
    assert has_element?(view, "#resume-run")
  end

  test "clicking stop on a run that stopped meanwhile shows why and offers to resume", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :done, 2 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    set_status_quietly(run, :stopped)

    view |> element("#stop-run") |> render_click()

    assert has_element?(view, "#flash-error", "The research is no longer running.")
    assert has_element?(view, "#resume-run")
  end

  test "clicking resume on a run that is running again meanwhile shows why and offers to stop", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run, account: scope.account, status: :stopped, steps: build_run_steps(%{1 => :done, 2 => :waiting}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    set_status_quietly(run, :running)

    view |> element("#resume-run") |> render_click()

    assert has_element?(view, "#flash-error", "This research can't be resumed now.")
    assert has_element?(view, "#stop-run")
    refute_enqueued(worker: ExpandPhrases)
  end

  test "clicking stop on a run deleted meanwhile goes back to the runs with a not-found error", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    Repo.delete!(run)

    view |> element("#stop-run") |> render_click()

    assert {"/app/runs", %{"error" => "Research not found"}} = assert_redirect(view)
  end

  test "an update for a run deleted meanwhile goes back to the runs with a not-found error", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")
    Repo.delete!(run)

    Research.broadcast_run_updated(run)

    assert {"/app/runs", %{"error" => "Research not found"}} = assert_redirect(view)
  end

  test "the run screen never says brief, page plan or choose, when done or while a stored Step 8 runs", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    awaiting =
      insert(:run, account: scope.account, status: :awaiting_choice, steps: build_run_steps(Map.new(1..7, &{&1, :done})))

    writing_steps = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps()
    writing = insert(:run, account: scope.account, status: :running, steps: writing_steps)

    for run <- [awaiting, writing] do
      {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

      refute visible_text(view) =~ @brief_word
      refute visible_text(view) =~ ~r/page plans?|choose/i
      refute page_title(view) =~ @brief_word
    end
  end

  defp visible_text(view), do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()

  defp running_step(number) do
    1..(number - 1)
    |> Map.new(&{&1, :done})
    |> Map.put(number, :running)
  end

  defp progress(phrase, overrides) do
    Map.merge(
      %{
        step: 5,
        checked: 1,
        total: 30,
        phrase: phrase.phrase,
        keyword_id: phrase.id,
        holders: "guides and blogs",
        verdict: :weak
      },
      overrides
    )
  end

  test "an Existing Site run says where the reading of its site stands and links to \"Your site\"", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run,
        account: scope.account,
        mode: :existing_site,
        domain: "strona-testowa.example",
        steps: build_run_steps(%{1 => :running})
      )

    site_scan = insert(:site_scan, run: run, status: :scanning, pages_read: 3)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-site-scan", "I'm reading strona-testowa.example: 3 pages so far.")
    assert has_element?(view, ~s(#run-site-scan-link[href="/app/runs/#{run.id}/site"]), "Your site")

    site_scan |> Ecto.Changeset.change(status: :done, pages_read: 9) |> Repo.update!() |> SiteScans.broadcast_updated()

    assert has_element?(view, "#run-site-scan", "I read 9 pages of strona-testowa.example.")
  end

  test "the progress of the scan names an international site in its Unicode form", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run,
        account: scope.account,
        mode: :existing_site,
        domain: "xn--w-uga1v8h.pl",
        steps: build_run_steps(%{1 => :running})
      )

    insert(:site_scan, run: run, status: :scanning, pages_read: 3)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-site-scan", "I'm reading żółw.pl: 3 pages so far.")
  end

  test "a New Idea run says nothing about a site", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(%{1 => :running}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    refute has_element?(view, "#run-site-scan")
  end

  defp finish_step(run, number, result) do
    RunStep
    |> Repo.get_by!(run_id: run.id, number: number)
    |> RunStep.finish_changeset(%{status: :done, result: result})
    |> Repo.update!()
  end

  defp put_result(%RunStep{number: number} = step, number, result), do: %{step | result: result}
  defp put_result(step, _number, _result), do: step

  defp put_error(%RunStep{number: number} = step, number, error), do: %{step | error: error}
  defp put_error(step, _number, _error), do: step

  defp put_started_at(%RunStep{number: number} = step, number, started_at), do: %{step | started_at: started_at}
  defp put_started_at(step, _number, _started_at), do: step

  defp put_finished_at(%RunStep{number: number} = step, number), do: %{step | finished_at: DateTime.utc_now(:second)}
  defp put_finished_at(step, _number), do: step

  defp insert_done_step(number, seconds) do
    finished_at = DateTime.shift(DateTime.utc_now(:second), minute: -10)
    steps = 1..number |> Map.new(&{&1, :done}) |> build_run_steps()

    run = insert(:run, status: :awaiting_choice, steps: steps)

    RunStep
    |> Repo.get_by!(run_id: run.id, number: number)
    |> Ecto.Changeset.change(started_at: DateTime.shift(finished_at, second: -seconds), finished_at: finished_at)
    |> Repo.update!()
  end

  defp set_status_quietly(run, status) do
    run |> Ecto.Changeset.change(status: status) |> Repo.update!()
  end
end
