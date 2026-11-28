defmodule Dirmoon.WelcomeEmails do
  @moduledoc """
  The Welcome Emails: two emails a User who agreed to them gets, the Welcome
  one day and the Guide seven days after agreeing. They are sent only to a
  User who has signed in at least once and hasn't stopped them.
  """
  import Ecto.Query

  alias Dirmoon.Accounts
  alias Dirmoon.Accounts.User
  alias Dirmoon.Mailer
  alias Dirmoon.Repo
  alias Dirmoon.WelcomeEmails.Delivery
  alias Dirmoon.WelcomeEmails.Email
  alias Dirmoon.Workers.SendWelcomeEmail

  require Logger

  @days_after_agreement %{welcome: 1, guide: 7}

  @doc """
  The kinds of Welcome Email, in the order they are sent.
  """
  def kinds, do: Ecto.Enum.values(Delivery, :kind)

  @doc """
  Records that the User agreed to the Welcome Emails.

  Returns one of:

    * `{:ok, user, :first_time}`: the agreement is recorded now.
    * `{:ok, user, :already}`: the User had already agreed and hasn't
      stopped the emails; the time they first agreed is kept.
    * `{:ok, user, :stopped}`: the User had stopped the emails, whether or
      not they agreed before; nothing is recorded.

  Stopping is final: agreeing never clears it and never records an
  agreement for a User who stopped, so nothing is scheduled for them. Of two
  agreements made at once, only one gets `:first_time`.
  """
  def agree(%User{id: user_id}) do
    now = DateTime.utc_now(:second)

    {recorded_count, _} =
      user_id
      |> where_user()
      |> where([user: user], is_nil(user.welcome_emails_agreed_at) and is_nil(user.welcome_emails_stopped_at))
      |> Repo.update_all(set: [welcome_emails_agreed_at: now, updated_at: now])

    user = Repo.get!(User, user_id)

    {:ok, user, agreement_outcome(recorded_count, user)}
  end

  @doc """
  Records that the User with this email agreed to the Welcome Emails when
  signing up, and the first time schedules both (`schedule/2`) with the
  links `links_fun` builds for that User. The agreement and the scheduling
  are kept together or not at all.

  Returns one of:

    * `{:ok, :first_time | :already | :stopped}`: as `agree/1`; only
      `:first_time` schedules anything.
    * `{:error, :no_user}`: no User has this email; nothing changes.
    * `{:error, :not_scheduled}`: the emails couldn't be scheduled, so no
      agreement is recorded. It is logged with the User's id, never the
      email address, so the sign-up that called this still answers as
      usual.
  """
  def agree_at_sign_up(email, links_fun) when is_function(links_fun, 1) do
    case Accounts.get_user_by_email(email) do
      nil -> {:error, :no_user}
      user -> agree_and_schedule(user, links_fun)
    end
  end

  @doc """
  Schedules the Welcome one day and the Guide seven days after the User
  agreed, each sent with `links` (`%{app_url:, stop_url:, mark_url:}`).
  Both are scheduled or neither is. Returns `{:ok, jobs}`.
  """
  def schedule(%User{id: user_id, welcome_emails_agreed_at: %DateTime{} = agreed_at}, links) do
    Repo.transact(fn ->
      {:ok,
       Enum.map(kinds(), fn kind ->
         %{user_id: user_id, kind: kind, links: links}
         |> SendWelcomeEmail.new_for(
           scheduled_at: DateTime.shift(agreed_at, day: Map.fetch!(@days_after_agreement, kind))
         )
         |> Oban.insert!()
       end)}
    end)
  end

  @doc """
  Stops the Welcome Emails for the User. Stopping again keeps the time they
  first stopped. Works for a User who never agreed.
  """
  def stop(%User{id: user_id}) do
    now = DateTime.utc_now(:second)

    user_id
    |> where_user()
    |> where([user: user], is_nil(user.welcome_emails_stopped_at))
    |> Repo.update_all(set: [welcome_emails_stopped_at: now, updated_at: now])

    {:ok, Repo.get!(User, user_id)}
  end

  @doc """
  Whether the User has stopped the Welcome Emails.
  """
  def stopped?(%User{welcome_emails_stopped_at: stopped_at}), do: not is_nil(stopped_at)

  @doc """
  Sends the Welcome Email of the given kind to the User, at most once.

  `links` are the addresses `Dirmoon.WelcomeEmails.Email.build/3` takes.
  Returns one of:

    * `:sent`: the mail service accepted the email and its delivery is
      recorded.
    * `{:skipped, reason}`: nothing is sent, and sending later won't change
      that. `reason` is `:no_user` (the User no longer exists),
      `:never_signed_in` (they never used a sign-in link), `:not_agreed`,
      `:stopped` or `:already_sent`.
    * `{:error, reason}`: the mail service refused the email; nothing is
      recorded, so it can be sent again.

  The delivery is recorded before the email is sent and removed when the
  mail service refuses it, so two sends of the same email at once send it
  once, and no database transaction stays open while the mail service
  answers. So a delivery row means the email was reserved or sent: if the
  node dies, the job is killed at shutdown or the delete fails between the
  insert and the end of the send, the email counts as sent but never went
  out. That is chosen on purpose: sending at most once wins over sending at
  least once.
  """
  def deliver(user_id, %{kind: kind, links: links}) do
    with {:ok, user} <- user_id |> Accounts.get_user() |> recipient(),
         {:ok, delivery} <- reserve_delivery(user, kind) do
      send_reserved(user, %{delivery: delivery, links: links})
    end
  end

  defp agree_and_schedule(%User{id: user_id} = user, links_fun) do
    Repo.transact(fn ->
      case agree(user) do
        {:ok, agreed_user, :first_time} ->
          {:ok, _jobs} = schedule(agreed_user, links_fun.(agreed_user))
          {:ok, :first_time}

        {:ok, _user, outcome} ->
          {:ok, outcome}
      end
    end)
  catch
    kind, _reason -> log_not_scheduled(user_id, kind)
  end

  defp log_not_scheduled(user_id, kind) do
    Logger.warning("The Welcome Emails were not scheduled for user #{inspect(user_id)}: #{kind}")
    {:error, :not_scheduled}
  end

  defp recipient(nil), do: {:skipped, :no_user}
  defp recipient(%User{confirmed_at: nil}), do: {:skipped, :never_signed_in}
  defp recipient(%User{welcome_emails_agreed_at: nil}), do: {:skipped, :not_agreed}
  defp recipient(%User{welcome_emails_stopped_at: nil} = user), do: {:ok, user}
  defp recipient(%User{}), do: {:skipped, :stopped}

  defp reserve_delivery(%User{id: user_id}, kind) do
    case Repo.insert(%Delivery{user_id: user_id, kind: kind}, on_conflict: :nothing, conflict_target: [:user_id, :kind]) do
      {:ok, %Delivery{id: nil}} -> {:skipped, :already_sent}
      {:ok, %Delivery{} = delivery} -> {:ok, delivery}
    end
  end

  defp send_reserved(user, %{delivery: delivery, links: links}) do
    case user |> Email.build(delivery.kind, links) |> Mailer.deliver() do
      {:ok, _metadata} ->
        :sent

      {:error, reason} ->
        Repo.delete!(delivery)
        {:error, reason}
    end
  end

  defp where_user(user_id) do
    User
    |> from(as: :user)
    |> where([user: user], user.id == ^user_id)
  end

  defp agreement_outcome(1, %User{}), do: :first_time
  defp agreement_outcome(0, %User{welcome_emails_stopped_at: nil}), do: :already
  defp agreement_outcome(0, %User{}), do: :stopped
end
