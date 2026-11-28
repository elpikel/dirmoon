defmodule Dirmoon.WelcomeEmailsTest do
  use Dirmoon.DataCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Swoosh.TestAssertions

  alias Dirmoon.Accounts.User
  alias Dirmoon.WelcomeEmails
  alias Dirmoon.WelcomeEmails.Delivery
  alias Dirmoon.Workers.SendWelcomeEmail

  test "agreeing for the first time records the moment the User agreed" do
    user = insert(:user)

    assert {:ok, %User{welcome_emails_agreed_at: agreed_at}, :first_time} = WelcomeEmails.agree(user)

    assert %User{welcome_emails_agreed_at: ^agreed_at} = Repo.get!(User, user.id)
    assert_in_delta DateTime.to_unix(agreed_at), DateTime.to_unix(DateTime.utc_now()), 5
  end

  test "agreeing again keeps the time the User first agreed" do
    agreed_at = days_from_now(-3)
    user = insert(:user, welcome_emails_agreed_at: agreed_at)

    assert {:ok, %User{welcome_emails_agreed_at: ^agreed_at}, :already} = WelcomeEmails.agree(user)
    assert %User{welcome_emails_agreed_at: ^agreed_at} = Repo.get!(User, user.id)
  end

  test "an agreement another request recorded after the User was loaded is not counted as the first again" do
    user = insert(:user)
    assert {:ok, _agreed_user, :first_time} = WelcomeEmails.agree(user)

    assert {:ok, %User{welcome_emails_agreed_at: %DateTime{}}, :already} = WelcomeEmails.agree(user)
  end

  test "a User who stopped the emails and agrees again stays stopped and is not agreed anew" do
    stopped_at = days_from_now(-2)
    user = insert(:user, welcome_emails_stopped_at: stopped_at)

    assert {:ok, %User{welcome_emails_agreed_at: nil, welcome_emails_stopped_at: ^stopped_at}, :stopped} =
             WelcomeEmails.agree(user)
  end

  test "a User who agreed, then stopped the emails, and agrees again stays stopped" do
    agreed_at = days_from_now(-6)
    stopped_at = days_from_now(-2)
    user = insert(:user, welcome_emails_agreed_at: agreed_at, welcome_emails_stopped_at: stopped_at)

    assert {:ok, %User{welcome_emails_agreed_at: ^agreed_at, welcome_emails_stopped_at: ^stopped_at}, :stopped} =
             WelcomeEmails.agree(user)
  end

  test "stopping records the moment the User stopped the emails" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    assert {:ok, %User{welcome_emails_stopped_at: stopped_at}} = WelcomeEmails.stop(user)

    assert %User{welcome_emails_stopped_at: ^stopped_at} = Repo.get!(User, user.id)
    assert_in_delta DateTime.to_unix(stopped_at), DateTime.to_unix(DateTime.utc_now()), 5
  end

  test "stopping twice keeps the time the User first stopped" do
    stopped_at = days_from_now(-4)
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-5), welcome_emails_stopped_at: stopped_at)

    assert {:ok, %User{welcome_emails_stopped_at: ^stopped_at}} = WelcomeEmails.stop(user)
    assert %User{welcome_emails_stopped_at: ^stopped_at} = Repo.get!(User, user.id)
  end

  test "a User who never agreed can stop the emails" do
    user = insert(:user)

    assert {:ok, %User{welcome_emails_agreed_at: nil, welcome_emails_stopped_at: %DateTime{}}} =
             WelcomeEmails.stop(user)
  end

  test "the Welcome Emails are the Welcome and the Guide" do
    assert WelcomeEmails.kinds() == [:welcome, :guide]
  end

  test "a User has at most one delivery of each Welcome Email" do
    delivery = insert(:welcome_email_delivery, kind: :guide)

    assert_raise Ecto.ConstraintError, fn ->
      insert(:welcome_email_delivery, user: delivery.user, kind: :guide)
    end
  end

  test "deleting a User deletes their deliveries" do
    delivery = insert(:welcome_email_delivery)

    Repo.delete!(delivery.user)

    refute Repo.get(Delivery, delivery.id)
  end

  test "the Welcome is sent to a User who agreed and signed in, and its delivery is recorded" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))

    assert :sent = WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()})

    assert_email_sent(to: user.email, subject: "Welcome to dirmoon: test your first idea")
    assert [%Delivery{kind: :welcome}] = deliveries_of(user)
  end

  test "the Guide is sent to a User who agreed and signed in, and its delivery is recorded" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-7))
    insert(:welcome_email_delivery, user: user, kind: :welcome)

    assert :sent = WelcomeEmails.deliver(user.id, %{kind: :guide, links: links()})

    assert_email_sent(to: user.email, subject: "Four checks before you build a business")
    assert [:welcome, :guide] = user |> deliveries_of() |> Enum.map(& &1.kind)
  end

  test "a User who no longer exists is skipped" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    Repo.delete!(user)

    assert {:skipped, :no_user} = WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()})
    refute_email_sent()
  end

  test "a User who has never used a sign-in link is skipped and nothing is recorded" do
    user = insert(:user, confirmed_at: nil, welcome_emails_agreed_at: days_from_now(-1))

    assert {:skipped, :never_signed_in} = WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()})
    refute_email_sent()
    assert deliveries_of(user) == []
  end

  test "a User who didn't agree is skipped" do
    user = insert(:user)

    assert {:skipped, :not_agreed} = WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()})
    refute_email_sent()
    assert deliveries_of(user) == []
  end

  test "a User who stopped the emails is skipped" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-3), welcome_emails_stopped_at: days_from_now(-1))

    assert {:skipped, :stopped} = WelcomeEmails.deliver(user.id, %{kind: :guide, links: links()})
    refute_email_sent()
    assert deliveries_of(user) == []
  end

  test "an email already recorded as sent to the User is not sent again" do
    user = insert(:user, welcome_emails_agreed_at: days_from_now(-1))
    delivery = insert(:welcome_email_delivery, user: user, kind: :welcome)

    assert {:skipped, :already_sent} = WelcomeEmails.deliver(user.id, %{kind: :welcome, links: links()})
    refute_email_sent()
    assert [%Delivery{id: delivery_id}] = deliveries_of(user)
    assert delivery_id == delivery.id
  end

  test "scheduling puts the Welcome one day and the Guide seven days after the User agreed" do
    agreed_at = days_from_now(-2)
    user = insert(:user, welcome_emails_agreed_at: agreed_at)

    WelcomeEmails.schedule(user, links())

    assert_enqueued(
      worker: SendWelcomeEmail,
      queue: :mail,
      args: %{"user_id" => user.id, "kind" => "welcome", "links" => stored_links()},
      scheduled_at: DateTime.shift(agreed_at, day: 1)
    )

    assert_enqueued(
      worker: SendWelcomeEmail,
      queue: :mail,
      args: %{"user_id" => user.id, "kind" => "guide", "links" => stored_links()},
      scheduled_at: DateTime.shift(agreed_at, week: 1)
    )
  end

  test "agreeing at sign-up for the first time records the agreement and schedules both emails from it" do
    user = insert(:user)

    assert {:ok, :first_time} = WelcomeEmails.agree_at_sign_up(user.email, fn _user -> links() end)

    %User{welcome_emails_agreed_at: %DateTime{} = agreed_at} = Repo.get!(User, user.id)

    assert_enqueued(
      worker: SendWelcomeEmail,
      args: %{"user_id" => user.id, "kind" => "welcome"},
      scheduled_at: DateTime.shift(agreed_at, day: 1)
    )

    assert_enqueued(
      worker: SendWelcomeEmail,
      args: %{"user_id" => user.id, "kind" => "guide"},
      scheduled_at: DateTime.shift(agreed_at, week: 1)
    )
  end

  test "agreeing at sign-up builds the email links for the User who agreed" do
    user = insert(:user)

    WelcomeEmails.agree_at_sign_up(user.email, fn %User{id: user_id} ->
      %{links() | stop_url: "https://dirmoon.test/emails/stop/#{user_id}"}
    end)

    assert_enqueued(
      worker: SendWelcomeEmail,
      args: %{"user_id" => user.id, "links" => %{"stop_url" => "https://dirmoon.test/emails/stop/#{user.id}"}}
    )
  end

  test "agreeing at sign-up when the User already agreed schedules nothing more and keeps the first agreement" do
    agreed_at = days_from_now(-3)
    user = insert(:user, welcome_emails_agreed_at: agreed_at)

    assert {:ok, :already} = WelcomeEmails.agree_at_sign_up(user.email, fn _user -> links() end)

    refute_enqueued(worker: SendWelcomeEmail, args: %{"user_id" => user.id})
    assert %User{welcome_emails_agreed_at: ^agreed_at} = Repo.get!(User, user.id)
  end

  test "agreeing at sign-up when the User stopped the emails schedules nothing and records no agreement" do
    user = insert(:user, welcome_emails_stopped_at: days_from_now(-1))

    assert {:ok, :stopped} = WelcomeEmails.agree_at_sign_up(user.email, fn _user -> links() end)

    refute_enqueued(worker: SendWelcomeEmail, args: %{"user_id" => user.id})
    assert %User{welcome_emails_agreed_at: nil} = Repo.get!(User, user.id)
  end

  test "agreeing at sign-up with an email no User has changes nothing and builds no links" do
    assert {:error, :no_user} =
             WelcomeEmails.agree_at_sign_up(unique_user_email(), fn _user -> flunk("links built for no User") end)

    refute_enqueued(worker: SendWelcomeEmail)
  end

  test "an agreement at sign-up whose emails can't be scheduled is not recorded, and is logged without the email address" do
    user = insert(:user)
    links_that_cannot_be_stored = %{links() | stop_url: self()}

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:error, :not_scheduled} =
                 WelcomeEmails.agree_at_sign_up(user.email, fn _user -> links_that_cannot_be_stored end)
      end)

    assert log =~ "The Welcome Emails were not scheduled for user #{user.id}"
    refute log =~ user.email
    refute_enqueued(worker: SendWelcomeEmail, args: %{"user_id" => user.id})
    assert %User{welcome_emails_agreed_at: nil} = Repo.get!(User, user.id)
  end

  defp deliveries_of(user) do
    Delivery
    |> from(as: :delivery)
    |> where([delivery: delivery], delivery.user_id == ^user.id)
    |> order_by([delivery: delivery], asc: delivery.id)
    |> Repo.all()
  end

  defp links do
    %{
      app_url: "https://dirmoon.test/app",
      stop_url: "https://dirmoon.test/emails/stop/token",
      mark_url: "https://dirmoon.test/images/email-mark.png"
    }
  end

  defp stored_links do
    Map.new(links(), fn {name, url} -> {Atom.to_string(name), url} end)
  end

  defp days_from_now(days), do: :second |> DateTime.utc_now() |> DateTime.shift(day: days)
end
