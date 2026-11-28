defmodule DirmoonWeb.WelcomeEmailsHTML do
  @moduledoc """
  The pages of the Welcome Emails' stop link, rendered by
  `DirmoonWeb.WelcomeEmailsController` on the sign-in shell: confirm,
  stopped and broken link. They name no email address (the token is not a
  sign-in) and show no flash notices: what a page has to say is on the page.

  See the `welcome_emails_html` directory for all templates available.
  """
  use DirmoonWeb, :html

  embed_templates "welcome_emails_html/*"
end
