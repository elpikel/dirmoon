defmodule DirmoonWeb.RemovedRoutesTest do
  use DirmoonWeb.ConnCase, async: true

  test "the page plans list and a page plan's screen are gone: both answer 404, even for a stored page", %{conn: conn} do
    %{conn: conn, scope: scope} = sign_up_and_log_in_user(%{conn: conn})
    run = insert(:run, account: scope.account, status: :awaiting_choice)
    page = insert(:page, run: run, niche: insert(:niche, run: run), status: :ready)

    for path <- ["/app/pages", "/app/pages/#{page.id}"] do
      assert conn |> get(path) |> html_response(404)
    end
  end
end
