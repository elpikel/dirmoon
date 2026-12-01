defmodule Dirmoon.Workers.SendWelcomeEmailTest do
  use Dirmoon.DataCase, async: false
  use Oban.Testing, repo: Dirmoon.Repo

  import Swoosh.TestAssertions

  alias Dirmoon.WelcomeEmails.Delivery
  alias Dirmoon.Workers.SendWelcomeEmail

  test "the Welcome's job sends the Welcome to a User who agreed and signed in" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    assert :ok = perform_job(SendWelcomeEmail, args(user, "welcome"))

    assert_email_sent(
      to: user.email,
      from: {"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)},
      subject: "Welcome to dirmoon: test your first idea"
    )

    assert [%Delivery{kind: :welcome}] = deliveries_of(user)
  end

  test "the Guide's job sends the Guide to a User who agreed and signed in" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-7))

    assert :ok = perform_job(SendWelcomeEmail, args(user, "guide"))

    assert_email_sent(
      to: user.email,
      from: {"dirmoon", Application.fetch_env!(:dirmoon, :mail_from)},
      subject: "Four checks before you build a business"
    )

    assert [%Delivery{kind: :guide}] = deliveries_of(user)
  end

  test "the job is built from the User, the kind and the links, on the mail queue" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    scheduled_at = days_from_now(1)

    {:ok, _job} =
      %{user_id: user.id, kind: :welcome, links: links()}
      |> SendWelcomeEmail.new_for(scheduled_at: scheduled_at)
      |> Oban.insert()

    assert_enqueued(worker: SendWelcomeEmail, queue: :mail, args: args(user, "welcome"), scheduled_at: scheduled_at)
  end

  test "the same Welcome Email can't be enqueued twice for a User" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    params = %{user_id: user.id, kind: :guide, links: links()}

    {:ok, _job} = params |> SendWelcomeEmail.new_for() |> Oban.insert()
    {:ok, duplicate} = params |> SendWelcomeEmail.new_for() |> Oban.insert()

    assert duplicate.conflict?
    assert [_only_one] = all_enqueued(worker: SendWelcomeEmail)
  end

  test "a User who has never used a sign-in link gets nothing and the job ends" do
    user = insert(:user, confirmed_at: nil, welcome_emails_agreed_at: days_from_now(-1))

    assert :ok = perform_job(SendWelcomeEmail, args(user, "welcome"))

    refute_email_sent()
    assert deliveries_of(user) == []
  end

  test "a User who didn't agree gets nothing and the job ends" do
    user = insert(:user)

    assert :ok = perform_job(SendWelcomeEmail, args(user, "guide"))

    refute_email_sent()
  end

  test "a User who stopped the emails gets nothing and the job ends" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-3), welcome_emails_stopped_at: days_from_now(-1))

    assert :ok = perform_job(SendWelcomeEmail, args(user, "welcome"))

    refute_email_sent()
  end

  test "a Welcome Email already sent to the User is not sent again" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    insert(:welcome_email_delivery, user: user, kind: :welcome)

    assert :ok = perform_job(SendWelcomeEmail, args(user, "welcome"))

    refute_email_sent()
    assert [%Delivery{kind: :welcome}] = deliveries_of(user)
  end

  test "a send the mail service refuses fails the job so it is retried, and nothing is recorded" do
    configured = Application.fetch_env!(:dirmoon, Dirmoon.Mailer)
    Application.put_env(:dirmoon, Dirmoon.Mailer, Keyword.put(configured, :adapter, Dirmoon.UnavailableMailerAdapter))
    on_exit(fn -> Application.put_env(:dirmoon, Dirmoon.Mailer, configured) end)
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    assert {:error, :mail_service_unavailable} = perform_job(SendWelcomeEmail, args(user, "welcome"))

    assert deliveries_of(user) == []
  end

  test "a refused send is retried for about a day and a half before the job gives up" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    max_attempts =
      %{user_id: user.id, kind: :welcome, links: links()}
      |> SendWelcomeEmail.new_for()
      |> Ecto.Changeset.get_field(:max_attempts)

    retry_seconds =
      1..(max_attempts - 1)
      |> Enum.map(&SendWelcomeEmail.backoff(%Oban.Job{attempt: &1, max_attempts: max_attempts}))
      |> Enum.sum()

    assert retry_seconds >= 36 * 3600
    assert retry_seconds <= 41 * 3600
  end

  test "a job for a User who no longer exists sends nothing and ends" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    Repo.delete!(user)

    assert :ok = perform_job(SendWelcomeEmail, args(user, "welcome"))

    refute_email_sent()
  end

  test "a job with an unknown kind sends nothing and is cancelled" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    assert {:cancel, :unknown_kind} = perform_job(SendWelcomeEmail, args(user, "reminder"))

    refute_email_sent()
    assert deliveries_of(user) == []
  end

  test "a Welcome Email job is stopped after a minute" do
    assert SendWelcomeEmail.timeout(%Oban.Job{}) == to_timeout(minute: 1)
  end

  defp args(user, kind) do
    %{
      "user_id" => user.id,
      "kind" => kind,
      "links" => %{
        "app_url" => "https://dirmoon.test/app",
        "stop_url" => "https://dirmoon.test/emails/stop/token",
        "mark_url" => "https://dirmoon.test/images/email-mark.png"
      }
    }
  end

  defp links do
    %{
      app_url: "https://dirmoon.test/app",
      stop_url: "https://dirmoon.test/emails/stop/token",
      mark_url: "https://dirmoon.test/images/email-mark.png"
    }
  end

  defp deliveries_of(user) do
    Delivery
    |> from(as: :delivery)
    |> where([delivery: delivery], delivery.user_id == ^user.id)
    |> Repo.all()
  end

  defp days_from_now(days), do: :second |> DateTime.utc_now() |> DateTime.shift(day: days)
end
