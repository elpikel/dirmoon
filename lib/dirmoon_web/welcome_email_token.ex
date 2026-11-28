defmodule DirmoonWeb.WelcomeEmailToken do
  @moduledoc """
  The signed token in a Welcome Email's stop link: it names the User whose
  emails the link stops. It never expires, so a stop link in an email sent
  long ago keeps working.
  """
  alias Dirmoon.Accounts.User

  @salt "welcome emails stop"

  @doc """
  Returns a token naming the User (or the User's id).
  """
  def sign(%User{id: user_id}), do: sign(user_id)
  def sign(user_id), do: Phoenix.Token.sign(DirmoonWeb.Endpoint, @salt, user_id)

  @doc """
  Returns `{:ok, user_id}` for a token `sign/1` made, `:error` for anything
  else.
  """
  def verify(token) do
    case Phoenix.Token.verify(DirmoonWeb.Endpoint, @salt, token, max_age: :infinity) do
      {:ok, user_id} -> {:ok, user_id}
      {:error, _reason} -> :error
    end
  end
end
