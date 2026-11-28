defmodule DirmoonWeb.Controllers.SignUp.CreateTest do
  use DirmoonWeb.ConnCase, async: true
  use Oban.Testing, repo: Dirmoon.Repo

  import Swoosh.TestAssertions

  alias Dirmoon.Accounts.Account
  alias Dirmoon.Accounts.Membership
  alias Dirmoon.Accounts.User
  alias Dirmoon.Repo
  alias Dirmoon.Workers.SendWelcomeEmail
  alias DirmoonWeb.WelcomeEmailToken

  @ticked "true"
  @unticked "false"

  test "signing up with a new email creates a user, their account and membership", %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => email}})

    user = Repo.get_by!(User, email: email)
    membership = Repo.get_by!(Membership, user_id: user.id)
    assert Repo.get!(Account, membership.account_id)
  end

  test "signing up with a new email sends a sign-in link to that address", %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => email}})

    assert_email_sent(fn sent_email ->
      assert sent_email.to == [{"", email}]
      assert sent_email.text_body =~ "/users/log-in/"
    end)
  end

  test "a signed-in user submitting the sign-up form is sent to the app and nothing is created or mailed",
       %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    email = unique_user_email()

    conn = post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => email}})

    assert redirected_to(conn) == ~p"/app"
    refute Repo.get_by(User, email: email)
    assert_no_email_sent()
  end

  test "signing up from the hero form brings the visitor back to a confirmation that the link was sent",
       %{conn: conn} do
    email = unique_user_email()

    conn = post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => email}})

    assert redirected_to(conn) == ~p"/"

    document = conn |> recycle() |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-hero #sign-up-confirmation-hero") |> squish() ==
             "We sent a sign-in link to #{email}. Check your inbox."

    assert document |> LazyHTML.query("form#sign-up-form-hero") |> Enum.count() == 0
  end

  test "signing up from the closing form brings the visitor back to the closing band's confirmation",
       %{conn: conn} do
    email = unique_user_email()

    conn = post(conn, ~p"/sign-up", %{"form" => "closing", "user" => %{"email" => email}})

    assert redirected_to(conn) == ~p"/" <> "#closing"

    document = conn |> recycle() |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#closing #sign-up-confirmation-closing") |> squish() ==
             "We sent a sign-in link to #{email}. Check your inbox."
  end

  test "signing up with an email that already has a User gets the same confirmation and a sign-in link, without a new account",
       %{conn: conn} do
    user = insert(:user)
    account_count = Repo.aggregate(Account, :count)

    conn = post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => user.email}})

    assert redirected_to(conn) == ~p"/"
    assert Repo.aggregate(Account, :count) == account_count

    assert_email_sent(fn sent_email ->
      assert sent_email.to == [{"", user.email}]
      assert sent_email.text_body =~ "/users/log-in/"
    end)

    document = conn |> recycle() |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#sign-up-confirmation-hero") |> squish() ==
             "We sent a sign-in link to #{user.email}. Check your inbox."
  end

  test "signing up with an invalid email shows the error on the submitted form and creates nothing",
       %{conn: conn} do
    user_count = Repo.aggregate(User, :count)
    account_count = Repo.aggregate(Account, :count)

    conn = post(conn, ~p"/sign-up", %{"form" => "closing", "user" => %{"email" => "not an email"}})

    document = conn |> html_response(422) |> LazyHTML.from_document()

    closing_form = LazyHTML.query(document, "form#sign-up-form-closing")
    hero_form = LazyHTML.query(document, "form#sign-up-form-hero")

    assert closing_form |> LazyHTML.query("input[type=email]") |> LazyHTML.attribute("value") == ["not an email"]
    assert squish(closing_form) =~ "Enter a valid email address."
    refute squish(hero_form) =~ "Enter a valid email address."

    assert Repo.aggregate(User, :count) == user_count
    assert Repo.aggregate(Account, :count) == account_count
    assert_no_email_sent()
  end

  test "signing up with the emails box ticked records the agreement and schedules the Welcome and the Guide",
       %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", sign_up_params(email, @ticked))

    %User{welcome_emails_agreed_at: %DateTime{} = agreed_at} = user = Repo.get_by!(User, email: email)
    assert_in_delta DateTime.to_unix(agreed_at), DateTime.to_unix(DateTime.utc_now()), 5

    assert [{"welcome", welcome_at}, {"guide", guide_at}] =
             user |> welcome_email_jobs() |> Enum.map(&{&1.args["kind"], &1.scheduled_at})

    assert DateTime.compare(welcome_at, DateTime.shift(agreed_at, day: 1)) == :eq
    assert DateTime.compare(guide_at, DateTime.shift(agreed_at, week: 1)) == :eq
  end

  test "the scheduled emails link to the app, to the mark's plain address and to a stop page for that User",
       %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", sign_up_params(email, @ticked))

    user = Repo.get_by!(User, email: email)
    [welcome_links, guide_links] = user |> welcome_email_jobs() |> Enum.map(& &1.args["links"])
    base_url = DirmoonWeb.Endpoint.url()

    assert welcome_links == guide_links
    assert welcome_links["app_url"] == base_url <> "/app"
    assert welcome_links["mark_url"] == base_url <> "/images/email-mark.png"
    token = welcome_links["stop_url"] |> URI.parse() |> Map.fetch!(:path) |> Path.basename()
    assert welcome_links["stop_url"] == url(~p"/emails/stop/#{token}")
    assert WelcomeEmailToken.verify(token) == {:ok, user.id}
  end

  test "signing up with the emails box unticked records no agreement and schedules nothing", %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", sign_up_params(email, @unticked))

    user = Repo.get_by!(User, email: email)
    assert user.welcome_emails_agreed_at == nil
    assert welcome_email_jobs(user) == []
  end

  test "signing up without the emails box in the form records no agreement and schedules nothing", %{conn: conn} do
    email = unique_user_email()

    post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => email}})

    user = Repo.get_by!(User, email: email)
    assert user.welcome_emails_agreed_at == nil
    assert welcome_email_jobs(user) == []
  end

  test "a value for the emails box other than the ticked one is not an agreement", %{conn: conn} do
    users =
      for crafted_value <- ["on", "yes", "TRUE", "1", ""] do
        email = unique_user_email()
        post(conn, ~p"/sign-up", sign_up_params(email, crafted_value))
        Repo.get_by!(User, email: email)
      end

    assert Enum.all?(users, &(&1.welcome_emails_agreed_at == nil))
    assert Enum.flat_map(users, &welcome_email_jobs/1) == []
  end

  test "a User who signed up without agreeing can agree by signing up again with the box ticked", %{conn: conn} do
    user = insert(:user)

    post(conn, ~p"/sign-up", sign_up_params(user.email, @ticked))

    %User{welcome_emails_agreed_at: %DateTime{} = agreed_at} = Repo.get!(User, user.id)
    assert_in_delta DateTime.to_unix(agreed_at), DateTime.to_unix(DateTime.utc_now()), 5

    assert [{"welcome", welcome_at}, {"guide", guide_at}] =
             user |> welcome_email_jobs() |> Enum.map(&{&1.args["kind"], &1.scheduled_at})

    assert DateTime.compare(welcome_at, DateTime.shift(agreed_at, day: 1)) == :eq
    assert DateTime.compare(guide_at, DateTime.shift(agreed_at, week: 1)) == :eq
  end

  test "a User who already agreed and signs up again with the box ticked gets nothing more scheduled",
       %{conn: conn} do
    email = unique_user_email()
    post(conn, ~p"/sign-up", sign_up_params(email, @ticked))
    %User{welcome_emails_agreed_at: agreed_at} = user = Repo.get_by!(User, email: email)
    scheduled_ids = user |> welcome_email_jobs() |> Enum.map(& &1.id)

    post(build_conn(), ~p"/sign-up", sign_up_params(email, @ticked))

    assert [_welcome_id, _guide_id] = scheduled_ids
    assert user |> welcome_email_jobs() |> Enum.map(& &1.id) == scheduled_ids
    assert %User{welcome_emails_agreed_at: ^agreed_at} = Repo.get!(User, user.id)
  end

  test "a User who stopped the emails and signs up again with the box ticked gets nothing scheduled",
       %{conn: conn} do
    user = insert(:user, welcome_emails_stopped_at: DateTime.utc_now(:second))

    post(conn, ~p"/sign-up", sign_up_params(user.email, @ticked))

    assert welcome_email_jobs(user) == []
    assert %User{welcome_emails_agreed_at: nil} = Repo.get!(User, user.id)
  end

  test "a sign-up answers the same with and without the box ticked, for a new email and for an existing User",
       %{conn: conn} do
    existing_users = [insert(:user), insert(:user)]
    emails = [unique_user_email(), unique_user_email() | Enum.map(existing_users, & &1.email)]
    boxes = [@ticked, @unticked, @ticked, @unticked]

    answers =
      emails
      |> Enum.zip(boxes)
      |> Enum.map(fn {email, box} ->
        answered = post(conn, ~p"/sign-up", sign_up_params(email, box))

        {answered.status, redirected_to(answered),
         answered.assigns.flash |> Phoenix.Flash.get(:signed_up) |> String.replace(email, "EMAIL")}
      end)

    assert [{302, "/", "We sent a sign-in link to EMAIL. Check your inbox."}] = Enum.uniq(answers)
  end

  test "a sign-up with an invalid email and the box ticked shows the form again with the box still ticked",
       %{conn: conn} do
    conn =
      post(conn, ~p"/sign-up", %{
        "form" => "closing",
        "user" => %{"email" => "not an email", "welcome_emails" => @ticked}
      })

    document = conn |> html_response(422) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#sign-up-closing-welcome-emails[checked]") |> Enum.count() == 1
    assert document |> LazyHTML.query("#sign-up-hero-welcome-emails[checked]") |> Enum.count() == 0
    refute_enqueued(worker: SendWelcomeEmail)
  end

  test "a sign-up with an invalid email and the box unticked shows the form again with the box unticked",
       %{conn: conn} do
    conn =
      post(conn, ~p"/sign-up", %{"form" => "hero", "user" => %{"email" => "not an email", "welcome_emails" => @unticked}})

    document = conn |> html_response(422) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#sign-up-hero-welcome-emails[checked]") |> Enum.count() == 0
  end

  defp sign_up_params(email, welcome_emails_box) do
    %{"form" => "hero", "user" => %{"email" => email, "welcome_emails" => welcome_emails_box}}
  end

  defp welcome_email_jobs(%User{id: user_id}) do
    [worker: SendWelcomeEmail]
    |> all_enqueued()
    |> Enum.filter(&(&1.args["user_id"] == user_id))
    |> Enum.sort_by(& &1.scheduled_at, DateTime)
  end

  defp squish(node) do
    node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end
end
