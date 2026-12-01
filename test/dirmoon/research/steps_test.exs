defmodule Dirmoon.Research.StepsTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  alias Dirmoon.Research.RunStep
  alias Dirmoon.Research.Steps

  test "a Step's number is found by its key" do
    assert Steps.number!(:seeds) == 1
    assert Steps.number!(:competition) == 5
    assert Steps.number!(:brief) == 8
  end

  test "the app shows Steps 1 to 7 and never Step 8, the Brief" do
    assert Enum.map(Steps.shown(), & &1.number) == Enum.to_list(1..7)
    assert Enum.all?(1..7, &Steps.shown?/1)
    refute Steps.shown?(8)
  end

  test "an unknown Step key raises" do
    assert_raise KeyError, fn -> Steps.number!(:no_such_step) end
  end

  test "each Step's worker runs the Step that Steps assigns to it" do
    for %{number: number, worker: worker} <- Steps.all() do
      statuses = Map.new(Steps.numbers(), &{&1, :waiting})
      only_this_step_done = Map.put(statuses, number, :done)
      run = insert(:run, status: :running, steps: build_run_steps(only_this_step_done))

      assert :ok = perform_job(worker, %{run_id: run.id})
      assert step_statuses(run) == only_this_step_done
    end
  end

  defp step_statuses(run) do
    RunStep
    |> from(as: :run_step)
    |> where([run_step: run_step], run_step.run_id == ^run.id)
    |> select([run_step: run_step], {run_step.number, run_step.status})
    |> Repo.all()
    |> Map.new()
  end

  test "a new idea run shows six Steps without the site step, an existing site run all seven" do
    assert Enum.map(Steps.shown_for(:new_idea), & &1.number) == [1, 2, 3, 4, 5, 7]
    assert Enum.map(Steps.shown_for(:existing_site), & &1.number) == [1, 2, 3, 4, 5, 6, 7]
  end

  test "a Step's displayed number is its place among the Steps the run shows, none for a hidden one" do
    assert Steps.displayed_number(7, :new_idea) == 6
    assert Steps.displayed_number(5, :new_idea) == 5
    assert Steps.displayed_number(7, :existing_site) == 7
    assert Steps.displayed_number(6, :new_idea) == nil
    assert Steps.displayed_number(8, :existing_site) == nil
  end
end
