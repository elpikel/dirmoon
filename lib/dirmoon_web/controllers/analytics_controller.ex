defmodule DirmoonWeb.AnalyticsController do
  @moduledoc """
  First-party proxy for Plausible Analytics: `/js/stats.js` serves Plausible's
  script and `/api/event` forwards a page's events, both through dirmoon's own
  domain, so ad and tracker blockers don't drop them.

  The Plausible host comes from `config :dirmoon, DirmoonWeb.AnalyticsController,
  plausible_host:`. It is set in production only; without it both addresses
  answer 404 and no page loads the script (`enabled?/0`).

  Only the landing page loads the script (the root layout adds it to a page
  with a canonical address). Sign-in links and stop links carry a token in
  their address, so those pages must never be counted.

  The script is fetched from Plausible at most once an hour and kept in
  `:persistent_term`. An event's body is forwarded as it arrived, with the
  visitor's user agent and address, which Plausible needs to count a visit;
  it is never stored or logged here.
  """
  use DirmoonWeb, :controller

  @script_path "/js/script.outbound-links.tagged-events.js"
  @script_cache_key {__MODULE__, :script}
  @script_max_age_ms to_timeout(hour: 1)
  @event_max_bytes 64_000
  @receive_timeout 5_000

  @doc """
  Whether a Plausible host is configured, so pages may load the script.
  """
  def enabled?, do: is_binary(plausible_host())

  def script(conn, _params) do
    with true <- enabled?(),
         {:ok, script} <- cached_script() do
      conn
      |> put_resp_content_type("application/javascript")
      |> put_resp_header("cache-control", "public, max-age=3600")
      |> send_resp(200, script)
    else
      false -> send_resp(conn, 404, "")
      {:error, _reason} -> send_resp(conn, 502, "")
    end
  end

  def event(conn, _params) do
    with true <- enabled?(),
         {:ok, body, conn} <- read_body(conn, length: @event_max_bytes),
         {:ok, %Req.Response{status: status, body: answer}} <- forward_event(conn, body) do
      send_resp(conn, status, answer)
    else
      false -> send_resp(conn, 404, "")
      {:more, _partial_body, conn} -> send_resp(conn, 413, "")
      {:error, _reason} -> send_resp(conn, 502, "")
    end
  end

  defp cached_script do
    case :persistent_term.get(@script_cache_key, nil) do
      {script, fetched_at} when is_binary(script) ->
        if System.monotonic_time(:millisecond) - fetched_at < @script_max_age_ms,
          do: {:ok, script},
          else: fetch_script()

      nil ->
        fetch_script()
    end
  end

  defp fetch_script do
    case Req.get(request(), url: @script_path) do
      {:ok, %Req.Response{status: 200, body: script}} ->
        :persistent_term.put(@script_cache_key, {script, System.monotonic_time(:millisecond)})
        {:ok, script}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:unexpected_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp forward_event(conn, body) do
    Req.post(request(),
      url: "/api/event",
      body: body,
      headers: [
        {"content-type", "application/json"},
        {"user-agent", conn |> get_req_header("user-agent") |> List.first("")},
        {"x-forwarded-for", visitor_address(conn)}
      ]
    )
  end

  defp request do
    [base_url: "https://#{plausible_host()}", retry: false, decode_body: false, receive_timeout: @receive_timeout]
    |> Keyword.merge(config()[:req_options])
    |> Req.new()
  end

  # Behind Coolify's proxy the visitor's address is the first entry of
  # x-forwarded-for; without the header it is the connection's own address.
  defp visitor_address(conn) do
    case get_req_header(conn, "x-forwarded-for") do
      [forwarded | _rest] -> forwarded |> String.split(",") |> hd() |> String.trim()
      [] -> conn.remote_ip |> :inet.ntoa() |> to_string()
    end
  end

  defp plausible_host, do: config()[:plausible_host]

  defp config, do: Application.fetch_env!(:dirmoon, __MODULE__)
end
