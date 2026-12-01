defmodule DirmoonWeb.RunLiveTest do
  use DirmoonWeb.ConnCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Phoenix.LiveViewTest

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

  @brief_word ~r/\bbriefs?\b/i

  test "the seven Steps show with their number, name, result and status, and Step 8 is not shown", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    steps =
      %{1 => :done, 2 => :done, 3 => :done, 4 => :done, 5 => :running, 6 => :skipped}
      |> build_run_steps()
      |> Enum.map(&put_result(&1, 1, "A dozen seed phrases and questions"))

    run = insert(:run, account: scope.account, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#run-steps #step-1", "01")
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

  test "before they run, the seven Steps say in plain words what each one does", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, status: :stopped, steps: build_run_steps(%{}))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    steps = [
      {"Starting ideas", "I guess what customers might type into Google, and the questions they ask"},
      {"Real searches", "I look up what people really type into Google, starting from those ideas"},
      {"How often people search",
       "How many times a month people type each search, and what businesses pay Google for one ad click"},
      {"Topics", "I leave out searches that aren't about the business and sort the rest by what customers want"},
      {"Google's first page", "Who is on Google's first page for the searches people type most"},
      {"Where your site shows up", "Where your site already shows up on Google"},
      {"Which topics to go for",
       "I sort the topics into ones to go for, harder ones and ones to skip, by how often people search and how easy it is to get onto Google's first page"}
    ]

    for {{name, description}, number} <- Enum.with_index(steps, 1) do
      assert has_element?(view, "#step-#{number}", name)
      assert has_element?(view, "#step-#{number}", description)
    end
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

    Research.broadcast_progress(run, progress(insert(:phrase), %{checked: 6, total: 24}))

    assert has_element?(view, "#run-detail", "6 of 24 searches checked")
    assert has_element?(view, "#run-progress[role=progressbar][aria-valuenow='6'][aria-valuemax='24']")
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

    assert has_element?(view, "#step-5", "Who is on Google's first page for the searches people type most")

    Research.broadcast_progress(run, progress(insert(:phrase), %{checked: 4, total: 10}))

    assert has_element?(view, "#step-5", "4 of 10 searches checked")
    refute has_element?(view, "#step-5", "Who is on Google's first page for the searches people type most")
  end

  test "the status row shows the sentence built from the run's state", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(
             view,
             "#run-status-line",
             "I'm checking who is on Google's first page for the searches people type most. When I'm done, you'll see the answer and which topic is your best chance."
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

    finish_step(run, 7, "3 topics: 1 to go for, 1 harder, 1 to skip")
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

  test "a failed Step shows an error with its reason and the run offers to resume", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    steps =
      %{1 => :done, 2 => :failed}
      |> build_run_steps()
      |> Enum.map(&put_error(&1, 2, "No DataForSEO credentials"))

    run = insert(:run, account: scope.account, status: :failed, steps: steps)

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#step-2-status", "Failed")
    assert has_element?(view, "#step-2-error", "No DataForSEO credentials")
    assert has_element?(view, "#resume-run", "Resume")
    assert has_element?(view, "#run-status-line", "Step 2 failed: No DataForSEO credentials.")
  end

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

  test "the phrases so far link to the run's results", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))

    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    assert has_element?(view, "#show-phrases[href='/app/runs/#{run.id}/results']", "Show searches so far")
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

  test "progress of a Step other than Step 5 changes nothing on the screen", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(3)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    Research.broadcast_progress(run, progress(insert(:phrase), %{step: 3, checked: 2, total: 9}))

    assert has_element?(
             view,
             "#run-status-line",
             "I'm checking how many times a month people type each search and what businesses pay Google for one ad click."
           )

    refute has_element?(view, "#run-progress")
  end

  test "progress of Step 5 with nothing to check shows an empty progress bar", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, steps: build_run_steps(running_step(5)))
    {:ok, view, _html} = live(conn, ~p"/app/runs/#{run}")

    Research.broadcast_progress(run, progress(insert(:phrase), %{checked: 0, total: 0}))

    assert has_element?(view, "#run-progress[aria-valuemax='0'] > div[style='width: 0%']")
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

  defp set_status_quietly(run, status) do
    run |> Ecto.Changeset.change(status: status) |> Repo.update!()
  end
end
