defmodule DirmoonWeb.Controllers.Analytics.ScriptTest do
  # The script is kept in :persistent_term, which every test process shares.
  use DirmoonWeb.ConnCase, async: false

  alias DirmoonWeb.AnalyticsController

  @cache_key {AnalyticsController, :script}
  @script "window.plausible=function(){}"

  test "the script is fetched from Plausible and served as JavaScript that browsers may keep for an hour", %{conn: conn} do
    cold_cache()
    test_pid = self()

    Req.Test.stub(AnalyticsController, fn upstream ->
      send(test_pid, {:asked, upstream.method, upstream.host, upstream.request_path})
      Plug.Conn.send_resp(upstream, 200, @script)
    end)

    conn = get(conn, ~p"/js/stats.js")

    assert response(conn, 200) == @script
    assert [content_type] = get_resp_header(conn, "content-type")
    assert content_type =~ "application/javascript"
    assert get_resp_header(conn, "cache-control") == ["public, max-age=3600"]
    assert_received {:asked, "GET", "plausible.test", "/js/script.outbound-links.tagged-events.js"}
  end

  test "a second request within the hour is served from the kept copy, without asking Plausible again", %{conn: conn} do
    cold_cache()
    Req.Test.expect(AnalyticsController, 1, &Plug.Conn.send_resp(&1, 200, @script))

    assert conn |> get(~p"/js/stats.js") |> response(200) == @script
    assert conn |> get(~p"/js/stats.js") |> response(200) == @script

    Req.Test.verify!(AnalyticsController)
  end

  test "a copy older than an hour is fetched again", %{conn: conn} do
    cold_cache()
    two_hours_ago = System.monotonic_time(:millisecond) - to_timeout(hour: 2)
    :persistent_term.put(@cache_key, {"old script", two_hours_ago})
    Req.Test.stub(AnalyticsController, &Plug.Conn.send_resp(&1, 200, @script))

    assert conn |> get(~p"/js/stats.js") |> response(200) == @script
  end

  test "when Plausible answers with an error the script is a 502 and nothing is kept", %{conn: conn} do
    cold_cache()
    Req.Test.stub(AnalyticsController, &Plug.Conn.send_resp(&1, 500, "boom"))

    assert conn |> get(~p"/js/stats.js") |> response(502) == ""
    assert :persistent_term.get(@cache_key, nil) == nil
  end

  test "when Plausible can't be reached the script is a 502", %{conn: conn} do
    cold_cache()
    Req.Test.stub(AnalyticsController, &Req.Test.transport_error(&1, :econnrefused))

    assert conn |> get(~p"/js/stats.js") |> response(502) == ""
  end

  defp cold_cache do
    :persistent_term.erase(@cache_key)
    on_exit(fn -> :persistent_term.erase(@cache_key) end)
  end
end
