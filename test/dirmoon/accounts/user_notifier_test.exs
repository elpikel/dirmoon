defmodule Dirmoon.Accounts.UserNotifierTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.Accounts.UserNotifier
  alias Dirmoon.WelcomeEmails.Look

  @link "https://dirmoon.test/users/log-in/abc?x=1"

  test "the confirmation email is the welcome emails' card with the link as its one button" do
    user = build(:user, confirmed_at: nil)

    {:ok, email} = UserNotifier.deliver_login_instructions(user, @link)
    document = LazyHTML.from_document(email.html_body)

    assert document |> LazyHTML.query("[data-part=headline]") |> squish() == "Confirm your dirmoon account."
    assert document |> LazyHTML.query("[data-part=underline]") |> squish() == "dirmoon account."

    assert document |> LazyHTML.query("[data-part=content] p") |> squish() ==
             "Open the link below to confirm your account and sign in to dirmoon. The link works for 15 minutes."

    assert document |> LazyHTML.query("[data-part=button] a") |> squish() == "Confirm and sign in"
    assert document |> LazyHTML.query("[data-part=button] a") |> LazyHTML.attribute("href") == [@link]

    assert document |> LazyHTML.query("[data-part=footer]") |> squish() ==
             "If you didn't create a dirmoon account, ignore this email."
  end

  test "the sign-in email of a confirmed user has its own words and the same card" do
    user = build(:user, confirmed_at: DateTime.utc_now(:second))

    {:ok, email} = UserNotifier.deliver_login_instructions(user, @link)
    document = LazyHTML.from_document(email.html_body)

    assert email.subject == "Your dirmoon sign-in link"
    assert document |> LazyHTML.query("[data-part=headline]") |> squish() == "Your sign-in link for dirmoon."
    assert document |> LazyHTML.query("[data-part=button] a") |> squish() == "Sign in to dirmoon"
    assert document |> LazyHTML.query("[data-part=button] a") |> LazyHTML.attribute("href") == [@link]

    assert document |> LazyHTML.query("[data-part=footer]") |> squish() ==
             "If you didn't ask to sign in, ignore this email."

    assert document |> LazyHTML.query("[data-part=card]") |> Enum.count() == 1
  end

  test "the email-change email has its own words and the same card" do
    user = build(:user)

    {:ok, email} = UserNotifier.deliver_update_email_instructions(user, @link)
    document = LazyHTML.from_document(email.html_body)

    assert email.subject == "Confirm your new email address"
    assert document |> LazyHTML.query("[data-part=headline]") |> squish() == "Confirm your new email address."
    assert document |> LazyHTML.query("[data-part=button] a") |> squish() == "Confirm new email"
    assert document |> LazyHTML.query("[data-part=button] a") |> LazyHTML.attribute("href") == [@link]

    assert document |> LazyHTML.query("[data-part=footer]") |> squish() ==
             "If you didn't ask for this change, ignore this email."
  end

  test "the moon mark is loaded from the site the link points to" do
    {:ok, email} = UserNotifier.deliver_login_instructions(build(:user), @link)

    assert email.html_body
           |> LazyHTML.from_document()
           |> LazyHTML.query("[data-part=brand] img")
           |> LazyHTML.attribute("src") == ["https://dirmoon.test/images/email-mark.png"]
  end

  test "these emails have no stop link: they are asked for one at a time" do
    {:ok, email} = UserNotifier.deliver_login_instructions(build(:user), @link)

    assert email.html_body |> LazyHTML.from_document() |> LazyHTML.query("[data-part=footer] a") |> Enum.count() == 0
    refute email.html_body =~ "Stop these emails"
    assert email.headers == %{}
  end

  test "the plain-text copy still holds the link as text" do
    {:ok, email} = UserNotifier.deliver_login_instructions(build(:user), @link)

    assert email.text_body =~ @link
  end

  test "the emails use no colour outside the email look's colours and no style sheet" do
    colours = Look.colours() |> Map.values() |> MapSet.new()
    {:ok, email} = UserNotifier.deliver_login_instructions(build(:user), @link)

    used = ~r/#[0-9a-fA-F]{6}\b/ |> Regex.scan(email.html_body) |> List.flatten() |> MapSet.new()

    assert MapSet.size(used) > 0
    assert MapSet.subset?(used, colours)
    assert email.html_body |> LazyHTML.from_document() |> LazyHTML.query("style, [class]") |> Enum.count() == 0
  end

  defp squish(node) do
    node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end
end
