defmodule DirmoonWeb.Controllers.WelcomeEmails.StopTest do
  use DirmoonWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Swoosh.TestAssertions

  alias Dirmoon.Accounts.User
  alias Dirmoon.Repo
  alias Dirmoon.WelcomeEmails
  alias DirmoonWeb.WelcomeEmailToken

  test "pressing the button stops the emails and the page says so", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))

    document = conn |> post(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#emails-stopped-title") |> squish() == "The emails are stopped."

    assert document |> LazyHTML.query("#emails-stopped-message") |> squish() ==
             "You won't get any more emails about using dirmoon. Sign-in links still arrive when you ask for one."

    assert %DateTime{} = Repo.get!(User, user.id).welcome_emails_stopped_at
  end

  test "a mail program's one-click post, without a session or a form token, stops the emails" do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))

    conn =
      build_conn()
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> post(stop_path(user), "List-Unsubscribe=One-Click")

    assert conn.status == 200
    assert %DateTime{} = Repo.get!(User, user.id).welcome_emails_stopped_at
  end

  test "a mail program's one-click post sent as multipart form data stops the emails" do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))
    boundary = "one-click-boundary"

    body =
      "--#{boundary}\r\n" <>
        "content-disposition: form-data; name=\"List-Unsubscribe\"\r\n\r\n" <>
        "One-Click\r\n" <>
        "--#{boundary}--\r\n"

    conn =
      build_conn()
      |> put_req_header("content-type", "multipart/form-data; boundary=#{boundary}")
      |> post(stop_path(user), body)

    assert conn.status == 200
    assert %DateTime{} = Repo.get!(User, user.id).welcome_emails_stopped_at
  end

  test "a mail program that asks for another format than HTML still stops the emails" do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))

    conn =
      build_conn()
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> post(stop_path(user), "List-Unsubscribe=One-Click")

    assert conn.status == 200
    assert %DateTime{} = Repo.get!(User, user.id).welcome_emails_stopped_at
  end

  test "a signed-in User pressing the button stops their emails", %{conn: conn} do
    %{conn: conn, user: user} = sign_up_and_log_in_user(%{conn: conn})

    conn |> post(stop_path(user)) |> html_response(200)

    assert %DateTime{} = Repo.get!(User, user.id).welcome_emails_stopped_at
  end

  test "stopping sets no cookie and keeps no session", %{conn: conn} do
    user = insert(:user)

    conn = post(conn, stop_path(user))

    assert conn.resp_cookies == %{}
    assert get_resp_header(conn, "set-cookie") == []
  end

  test "stopping changes only the stop time, whatever else is posted", %{conn: conn} do
    user = insert(:user)
    other_user = insert(:user)
    user_before = Repo.get!(User, user.id)
    other_user_before = Repo.get!(User, other_user.id)

    post(conn, stop_path(user), %{
      "user_id" => other_user.id,
      "email" => unique_user_email(),
      "welcome_emails_agreed_at" => "2026-01-01T00:00:00Z",
      "welcome_emails_stopped_at" => "2026-01-01T00:00:00Z"
    })

    user_after = Repo.get!(User, user.id)

    assert Map.drop(user_after, [:welcome_emails_stopped_at, :updated_at]) ==
             Map.drop(user_before, [:welcome_emails_stopped_at, :updated_at])

    assert DateTime.after?(user_after.welcome_emails_stopped_at, ~U[2026-01-01 00:00:00Z])
    assert Repo.get!(User, other_user.id) == other_user_before
  end

  test "stopping never redirects, whatever return address is posted", %{conn: conn} do
    user = insert(:user)

    conn = post(conn, stop_path(user), %{"return_to" => "https://example.com", "redirect" => "https://example.com"})

    assert conn.status == 200
    assert get_resp_header(conn, "location") == []
  end

  test "stopping twice keeps the first stop time and says the emails are stopped", %{conn: conn} do
    stopped_at = DateTime.shift(DateTime.utc_now(:second), day: -3)
    user = insert(:user, welcome_emails_stopped_at: stopped_at)

    document = conn |> post(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#emails-stopped-title") |> squish() == "The emails are stopped."
    assert Repo.get!(User, user.id).welcome_emails_stopped_at == stopped_at
  end

  test "after stopping, the next Welcome Email is not sent", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))

    post(conn, stop_path(user))

    assert WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()}) == {:skipped, :stopped}
    assert_no_email_sent()
  end

  test "after stopping, a sign-in link is still sent when the User asks for one", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))
    post(conn, stop_path(user))

    {:ok, view, _html} = live(build_conn(), ~p"/users/log-in")

    view
    |> form("#login-form", user: %{email: user.email})
    |> render_submit()

    assert_email_sent(to: user.email)
  end

  test "posting to a stop link whose token names another User than it was signed for changes nothing",
       %{conn: conn} do
    signed_user = insert(:user)
    other_user = insert(:user)

    conn = post(conn, ~p"/emails/stop/#{tampered_token(signed_user, other_user)}")

    document = conn |> html_response(404) |> LazyHTML.from_document()
    assert document |> LazyHTML.query("#stop-link-broken-title") |> squish() == "This link doesn't work."
    assert Repo.get!(User, signed_user.id).welcome_emails_stopped_at == nil
    assert Repo.get!(User, other_user.id).welcome_emails_stopped_at == nil
  end

  test "posting to a stop link with a made-up token doesn't work", %{conn: conn} do
    user = insert(:user)

    conn = post(conn, ~p"/emails/stop/not-a-token")

    document = conn |> html_response(404) |> LazyHTML.from_document()
    assert document |> LazyHTML.query("#stop-link-broken-title") |> squish() == "This link doesn't work."
    assert Repo.get!(User, user.id).welcome_emails_stopped_at == nil
  end

  test "posting to a stop link for a User who was deleted looks exactly like a made-up link", %{conn: conn} do
    user = insert(:user)
    path = stop_path(user)
    Repo.delete!(user)

    deleted_user_conn = post(conn, path)
    made_up_conn = post(build_conn(), ~p"/emails/stop/not-a-token")

    assert deleted_user_conn.status == 404
    assert page_content(deleted_user_conn) == page_content(made_up_conn)
    refute Repo.get(User, user.id)
  end

  defp stop_path(user), do: ~p"/emails/stop/#{WelcomeEmailToken.sign(user)}"

  defp tampered_token(signed_user, other_user) do
    [protection, _signed_payload, signature] = signed_user |> WelcomeEmailToken.sign() |> String.split(".")
    [_protection, other_payload, _signature] = other_user |> WelcomeEmailToken.sign() |> String.split(".")
    Enum.join([protection, other_payload, signature], ".")
  end

  defp links do
    base_url = DirmoonWeb.Endpoint.url()

    %{
      app_url: base_url <> "/app",
      stop_url: base_url <> "/emails/stop/token",
      mark_url: base_url <> "/images/email-mark.png"
    }
  end

  defp page_content(conn) do
    conn |> html_response(404) |> LazyHTML.from_document() |> LazyHTML.query("main") |> LazyHTML.to_html()
  end

  defp squish(node), do: node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
