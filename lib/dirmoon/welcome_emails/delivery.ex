defmodule Dirmoon.WelcomeEmails.Delivery do
  @moduledoc """
  A Welcome Email reserved or sent to a User: one row per User and kind, so
  the same email is never sent twice. The row is written just before the
  send and removed when the mail service refuses it; if the send is cut
  short (the node dies, the job is killed at shutdown, the delete fails) the
  row stays and the email counts as sent though it never went out. At most
  once wins over at least once (`Dirmoon.WelcomeEmails.deliver/2`).
  """
  use Ecto.Schema

  alias Dirmoon.Accounts.User

  schema "welcome_email_deliveries" do
    field :kind, Ecto.Enum, values: [:welcome, :guide]

    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end
end
