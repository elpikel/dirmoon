defmodule DirmoonWeb.RunsLiveTest do
  use DirmoonWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  test "the Account's runs are listed newest first", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    oldest = insert(:run, account: scope.account, inserted_at: ~U[2026-10-02 09:00:00Z])
    newest = insert(:run, account: scope.account, inserted_at: ~U[2026-11-20 09:00:00Z])
    middle = insert(:run, account: scope.account, inserted_at: ~U[2026-11-01 09:00:00Z])

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    row_ids =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#runs > li")
      |> LazyHTML.attribute("id")
      |> Enum.reject(&(&1 == "runs-empty"))

    assert row_ids == ["runs-#{newest.id}", "runs-#{middle.id}", "runs-#{oldest.id}"]
  end

  test "a row shows the description's first sentence, mode, location, status and date", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    run =
      insert(:run,
        account: scope.account,
        description: "Wypożyczalnia rowerów cargo. Dowozimy rowery pod dom.",
        city: "Toruń",
        status: :running,
        inserted_at: ~U[2026-11-03 12:00:00Z]
      )

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{run.id}", "Wypożyczalnia rowerów cargo")
    refute has_element?(view, "#runs-#{run.id}", "Dowozimy rowery pod dom")
    assert has_element?(view, "#runs-#{run.id}", "New idea")
    assert has_element?(view, "#runs-#{run.id}", "Toruń, Poland")
    assert has_element?(view, "#runs-#{run.id}-status", "In progress")
    assert has_element?(view, "#runs-#{run.id}", "3 Nov 2026")
  end

  test "a whole-world run's row says Whole world where a country run names its country", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:whole_world_run, account: scope.account)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{run.id}", "New idea · Whole world")
  end

  test "an Existing Site run shows its domain next to the mode", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, mode: :existing_site, domain: "rowery-cargo.example")

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{run.id}", "Existing site")
    assert has_element?(view, "#runs-#{run.id}", "rowery-cargo.example")
  end

  test "an Existing Site run with an international domain shows it in its Unicode form", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, mode: :existing_site, domain: "xn--w-uga1v8h.pl")

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{run.id}", "żółw.pl")
    refute has_element?(view, "#runs-#{run.id}", "xn--w-uga1v8h.pl")
  end

  test "no row shows what a run cost, even for a run with recorded paid requests", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account)
    insert(:api_request, run: run, cost: Decimal.new("0.075"))

    {:ok, view, html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{run.id}")
    refute has_element?(view, "[id$='-cost']")
    refute html =~ ~r/cost|\$/i
    refute render(view) =~ ~r/cost|\$/i
  end

  test "each status shows its label", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    labels = %{
      running: "In progress",
      stopped: "Stopped",
      failed: "Failed",
      awaiting_choice: "Done"
    }

    runs = Map.new(labels, fn {status, _label} -> {status, insert(:run, account: scope.account, status: status)} end)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    for {status, label} <- labels do
      assert has_element?(view, "#runs-#{runs[status].id}-status", label)
    end
  end

  test "runs before Step 7 has finished link to the run", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    runs = Enum.map([:running, :stopped, :failed], &insert(:run, account: scope.account, status: &1))

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    for run <- runs do
      assert has_element?(view, ~s|#runs-#{run.id} a[href="/app/runs/#{run.id}"]|)
    end
  end

  test "runs whose Step 7 has finished link to their results, whatever their status", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    awaiting_choice = 1..7 |> Map.new(&{&1, :done}) |> build_run_steps()
    writing_brief = 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps()

    runs = [
      insert(:run, account: scope.account, status: :awaiting_choice, steps: awaiting_choice),
      insert(:run, account: scope.account, status: :awaiting_choice, steps: build_run_steps(Map.new(1..8, &{&1, :done}))),
      insert(:run, account: scope.account, status: :running, steps: writing_brief)
    ]

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    for run <- runs do
      assert has_element?(view, ~s|#runs-#{run.id} a[href="/app/runs/#{run.id}/results"]|)
    end
  end

  test "the status row sums up the list in one sentence and counts the runs", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    insert(:run, account: scope.account, status: :stopped)
    insert(:run, account: scope.account, status: :awaiting_choice)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(
             view,
             "#runs-status-line",
             "You have 2 research runs: 1 done."
           )

    assert has_element?(view, "#app-note", "2 research runs")
    assert has_element?(view, "#app-context", "/ results")
    assert has_element?(view, "#app-main #runs-screen #runs")
    refute has_element?(view, "#runs-headline")
  end

  test "another Account's runs are not listed", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    own = insert(:run, account: scope.account)
    foreign = insert(:run)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{own.id}")
    refute has_element?(view, "#runs-#{foreign.id}")
  end

  test "with no runs the list invites the User to start one", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    insert(:run)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs #runs-empty")
    assert has_element?(view, ~s|#runs-empty a#start-first-research[href="/app/research/new"]|)
    assert has_element?(view, "#runs-status-line", "No research yet.")
  end

  test "the Wyniki nav link is marked as the current page", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, ~s|nav a[href="/app/runs"][aria-current="page"]|, "My researches")
  end

  test "a signed-out visitor is sent to sign in", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/app/runs")
  end

  test "the list of researches never mentions page plans or choosing, even for a run with a stored page", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})

    done =
      insert(:run, account: scope.account, status: :awaiting_choice, steps: build_run_steps(Map.new(1..8, &{&1, :done})))

    insert(:page, run: done, niche: insert(:niche, run: done), status: :ready)

    {:ok, view, _html} = live(conn, ~p"/app/runs")

    assert has_element?(view, "#runs-#{done.id}-status", "Done")
    text = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()
    refute text =~ ~r/page plans?|\bbriefs?\b|choose/i
    refute has_element?(view, "a[href^='/app/pages']")
  end
end
