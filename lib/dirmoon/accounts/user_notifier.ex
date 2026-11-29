defmodule Dirmoon.Accounts.UserNotifier do
  @moduledoc """
  The emails dirmoon sends to a User: sign-in links and email-change links.
  Each is HTML in the same look as the Welcome Emails
  (`Dirmoon.WelcomeEmails.Look`), with the link as its one button, and a
  plain-text copy that holds the link as text.
  """
  import Swoosh.Email

  alias Dirmoon.Accounts.User
  alias Dirmoon.Mailer
  alias Dirmoon.WelcomeEmails.Look

  @mark_path "/images/email-mark.png"

  @doc """
  Delivers the link that confirms a change of the user's email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(user.email, url, %{
      subject: "Confirm your new email address",
      headline: %{lead: "Confirm your", underlined: "new email address."},
      text: "Open the link below to change your email address in dirmoon.",
      button: "Confirm new email",
      footer: "If you didn't ask for this change, ignore this email.",
      text_body: """
      Hi,

      to change your email address in dirmoon, open this link:

      #{url}

      If you didn't ask for this change, ignore this email.

      dirmoon
      """
    })
  end

  @doc """
  Delivers a sign-in link: a confirmation for a new user, a plain sign-in
  link for a confirmed one.
  """
  def deliver_login_instructions(%User{confirmed_at: nil} = user, url) do
    deliver(user.email, url, %{
      subject: "Confirm your dirmoon account",
      headline: %{lead: "Confirm your", underlined: "dirmoon account."},
      text: "Open the link below to confirm your account and sign in to dirmoon. The link works for 15 minutes.",
      button: "Confirm and sign in",
      footer: "If you didn't create a dirmoon account, ignore this email.",
      text_body: """
      Hi,

      to confirm your account and sign in to dirmoon, open this link:

      #{url}

      The link works for 15 minutes. If you didn't create a dirmoon account, ignore this email.

      dirmoon
      """
    })
  end

  def deliver_login_instructions(%User{} = user, url) do
    deliver(user.email, url, %{
      subject: "Your dirmoon sign-in link",
      headline: %{lead: "Your sign-in link for", underlined: "dirmoon."},
      text: "Open the link below to sign in to dirmoon. The link works for 15 minutes.",
      button: "Sign in to dirmoon",
      footer: "If you didn't ask to sign in, ignore this email.",
      text_body: """
      Hi,

      to sign in to dirmoon, open this link:

      #{url}

      The link works for 15 minutes. If you didn't ask to sign in, ignore this email.

      dirmoon
      """
    })
  end

  defp deliver(recipient, url, message) do
    content = %{
      subject: message.subject,
      preheader: message.text,
      headline: message.headline,
      blocks: [%{type: :paragraph, text: message.text}, %{type: :button, label: message.button}],
      footer: message.footer
    }

    email =
      new()
      |> to(recipient)
      |> from({"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)})
      |> subject(message.subject)
      |> html_body(Look.html(content, %{app_url: url, stop_url: nil, mark_url: mark_url(url)}))
      |> text_body(message.text_body)

    with {:ok, _metadata} <- Mailer.deliver(email) do
      {:ok, email}
    end
  end

  # The moon mark is served by the same site the link points to.
  defp mark_url(url) do
    URI.to_string(%{URI.parse(url) | path: @mark_path, query: nil, fragment: nil})
  end
end
