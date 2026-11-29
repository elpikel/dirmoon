defmodule DirmoonWeb.Controllers.Analytics.EventTest do
  use DirmoonWeb.ConnCase, async: true

  alias DirmoonWeb.AnalyticsController

  @event ~s({"n":"pageview","u":"https://dirmoon.test/","d":"dirmoon.test"})

  test "an event is forwarded to Plausible as it arrived and Plausible's answer is passed back, with no CSRF token",
       %{conn: conn} do
    test_pid = self()

    Req.Test.stub(AnalyticsController, fn upstream ->
      {:ok, body, upstream} = Plug.Conn.read_body(upstream)
      send(test_pid, {:forwarded, upstream.method, upstream.host, upstream.request_path, body})
      Plug.Conn.send_resp(upstream, 202, "ok")
    end)

    conn = post_event(conn, @event)

    assert response(conn, 202) == "ok"
    assert_received {:forwarded, "POST", "plausible.test", "/api/event", @event}
  end

  test "Plausible gets the visitor's browser and the first address the proxy saw, which it needs to count a visit",
       %{conn: conn} do
    stub_and_report_headers()

    conn
    |> put_req_header("user-agent", "TestBrowser/1.0")
    |> put_req_header("x-forwarded-for", "203.0.113.7, 10.0.0.2")
    |> post_event(@event)

    assert_received {:headers, headers}
    assert headers["user-agent"] == "TestBrowser/1.0"
    assert headers["x-forwarded-for"] == "203.0.113.7"
    assert headers["content-type"] == "application/json"
  end

  test "without a proxy header the connection's own address is sent, and a missing browser name is sent empty",
       %{conn: conn} do
    stub_and_report_headers()

    post_event(conn, @event)

    assert_received {:headers, headers}
    assert headers["x-forwarded-for"] == "127.0.0.1"
    assert headers["user-agent"] == ""
  end

  test "an event larger than 64 kB is refused and nothing is forwarded", %{conn: conn} do
    Req.Test.stub(AnalyticsController, fn _upstream -> flunk("an oversized event was forwarded") end)

    conn = post_event(conn, String.duplicate("x", 64_001))

    assert response(conn, 413) == ""
  end

  test "when Plausible can't be reached the answer is a 502", %{conn: conn} do
    Req.Test.stub(AnalyticsController, &Req.Test.transport_error(&1, :timeout))

    assert conn |> post_event(@event) |> response(502) == ""
  end

  defp post_event(conn, body) do
    conn
    |> put_req_header("content-type", "text/plain")
    |> post(~p"/api/event", body)
  end

  defp stub_and_report_headers do
    test_pid = self()

    Req.Test.stub(AnalyticsController, fn upstream ->
      send(test_pid, {:headers, Map.new(upstream.req_headers)})
      Plug.Conn.send_resp(upstream, 202, "ok")
    end)
  end
end
