defmodule DirmoonWeb.WelcomeEmailsController do
  @moduledoc """
  The stop link at the bottom of every Welcome Email. `GET` only shows a
  page (mail scanners and link previews open links), asking to confirm
  unless the emails are already stopped. `POST` stops them: from the
  confirm page's button, or from a mail program's one-click unsubscribe
  (RFC 8058), which is why it runs without a session or CSRF check. The
  signed token in the address is the only proof, and the only input read.

  A token that doesn't verify and a token for a User who no longer exists
  get the same page.
  """
  use DirmoonWeb, :controller

  alias Dirmoon.Accounts
  alias Dirmoon.WelcomeEmails
  alias DirmoonWeb.WelcomeEmailToken

  def show(conn, %{"token" => token}) do
    case stop_link_user(token) do
      {:ok, user} -> render_for_user(conn, user, token)
      :error -> render_broken_link(conn)
    end
  end

  def stop(conn, %{"token" => token}) do
    case stop_link_user(token) do
      {:ok, user} ->
        {:ok, _stopped_user} = WelcomeEmails.stop(user)
        render(conn, :stopped)

      :error ->
        render_broken_link(conn)
    end
  end

  defp stop_link_user(token) do
    case WelcomeEmailToken.verify(token) do
      {:ok, user_id} -> user_id |> Accounts.get_user() |> found_user()
      :error -> :error
    end
  end

  defp found_user(nil), do: :error
  defp found_user(user), do: {:ok, user}

  defp render_for_user(conn, user, token) do
    if WelcomeEmails.stopped?(user) do
      render(conn, :stopped)
    else
      render(conn, :confirm, stop_path: ~p"/emails/stop/#{token}")
    end
  end

  defp render_broken_link(conn) do
    conn
    |> put_status(:not_found)
    |> render(:broken_link)
  end
end
