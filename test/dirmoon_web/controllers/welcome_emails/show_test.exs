defmodule DirmoonWeb.Controllers.WelcomeEmails.ShowTest do
  use DirmoonWeb.ConnCase, async: true

  alias Dirmoon.Accounts.User
  alias Dirmoon.Repo
  alias DirmoonWeb.WelcomeEmailToken

  test "a valid stop link opened signed out asks to confirm, with one button", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))

    document = conn |> get(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#stop-emails-title") |> squish() == "Stop the emails from dirmoon?"

    assert document |> LazyHTML.query("#stop-emails-message") |> squish() ==
             "We send two emails about using dirmoon. Press the button and we won't send you any more of them."

    assert document |> LazyHTML.query("button") |> Enum.count() == 1
    assert document |> LazyHTML.query("#stop-emails-button") |> squish() == "Stop these emails"
  end

  test "opening a valid stop link changes nothing", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))
    user_before = Repo.get!(User, user.id)

    get(conn, stop_path(user))

    assert Repo.get!(User, user.id) == user_before
    assert user_before.welcome_emails_stopped_at == nil
  end

  test "opening a valid stop link twice still changes nothing", %{conn: conn} do
    user = insert(:user, welcome_emails_agreed_at: DateTime.utc_now(:second))
    user_before = Repo.get!(User, user.id)

    get(conn, stop_path(user))
    get(build_conn(), stop_path(user))

    assert Repo.get!(User, user.id) == user_before
  end

  test "a signed-in User opening their stop link sees the same confirm page", %{conn: conn} do
    %{conn: conn, user: user} = sign_up_and_log_in_user(%{conn: conn})

    document = conn |> get(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#stop-emails-button") |> Enum.count() == 1
    assert Repo.get!(User, user.id).welcome_emails_stopped_at == nil
  end

  test "the confirm page's button posts to the stop link itself", %{conn: conn} do
    user = insert(:user)
    path = stop_path(user)

    document = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

    assert document
           |> LazyHTML.query("form#stop-emails-form[method=post][action='#{path}'] #stop-emails-button")
           |> Enum.count() == 1
  end

  test "the stop page asks search engines not to list it", %{conn: conn} do
    user = insert(:user)

    document = conn |> get(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("meta[name=robots][content=noindex]") |> Enum.count() == 1
    assert document |> LazyHTML.query("link[rel=canonical]") |> Enum.count() == 0
  end

  test "a User who already stopped sees that the emails are stopped", %{conn: conn} do
    stopped_at = DateTime.shift(DateTime.utc_now(:second), day: -3)
    user = insert(:user, welcome_emails_stopped_at: stopped_at)

    document = conn |> get(stop_path(user)) |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#emails-stopped-title") |> squish() == "The emails are stopped."
    assert document |> LazyHTML.query("#stop-emails-button") |> Enum.count() == 0
    assert Repo.get!(User, user.id).welcome_emails_stopped_at == stopped_at
  end

  test "a stop link whose token names another User than it was signed for doesn't work", %{conn: conn} do
    signed_user = insert(:user)
    other_user = insert(:user)

    conn = get(conn, ~p"/emails/stop/#{tampered_token(signed_user, other_user)}")

    document = conn |> html_response(404) |> LazyHTML.from_document()
    assert document |> LazyHTML.query("#stop-link-broken-title") |> squish() == "This link doesn't work."

    assert document |> LazyHTML.query("#stop-link-broken-message") |> squish() ==
             "Open the stop link at the bottom of the email again, and make sure the whole address is used."

    assert document |> LazyHTML.query("button") |> Enum.count() == 0
  end

  test "a stop link with a made-up token doesn't work", %{conn: conn} do
    document = conn |> get(~p"/emails/stop/not-a-token") |> html_response(404) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#stop-link-broken-title") |> squish() == "This link doesn't work."
  end

  test "a stop link for a User who was deleted looks exactly like a made-up link", %{conn: conn} do
    user = insert(:user)
    path = stop_path(user)
    Repo.delete!(user)

    deleted_user_conn = get(conn, path)
    made_up_conn = get(build_conn(), ~p"/emails/stop/not-a-token")

    assert deleted_user_conn.status == 404
    assert page_content(deleted_user_conn) == page_content(made_up_conn)
  end

  defp stop_path(user), do: ~p"/emails/stop/#{WelcomeEmailToken.sign(user)}"

  defp tampered_token(signed_user, other_user) do
    [protection, _signed_payload, signature] = signed_user |> WelcomeEmailToken.sign() |> String.split(".")
    [_protection, other_payload, _signature] = other_user |> WelcomeEmailToken.sign() |> String.split(".")
    Enum.join([protection, other_payload, signature], ".")
  end

  defp page_content(conn) do
    conn |> html_response(404) |> LazyHTML.from_document() |> LazyHTML.query("main") |> LazyHTML.to_html()
  end

  defp squish(node), do: node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
end
