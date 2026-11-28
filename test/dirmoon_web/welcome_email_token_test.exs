defmodule DirmoonWeb.WelcomeEmailTokenTest do
  use Dirmoon.DataCase, async: true

  alias DirmoonWeb.WelcomeEmailToken

  test "a token signed for a User verifies to that User's id" do
    user = insert(:user)

    assert WelcomeEmailToken.verify(WelcomeEmailToken.sign(user)) == {:ok, user.id}
  end

  test "a token signed for a User's id verifies to that id" do
    user = insert(:user)

    assert WelcomeEmailToken.verify(WelcomeEmailToken.sign(user.id)) == {:ok, user.id}
  end

  test "a token changed to name another User doesn't verify" do
    [protected, _payload, signature] = :user |> insert() |> WelcomeEmailToken.sign() |> String.split(".")
    [_protected, other_payload, _signature] = :user |> insert() |> WelcomeEmailToken.sign() |> String.split(".")

    assert WelcomeEmailToken.verify(Enum.join([protected, other_payload, signature], ".")) == :error
  end

  test "text that isn't a token doesn't verify" do
    assert WelcomeEmailToken.verify("not-a-token") == :error
  end

  test "a token signed for something else doesn't verify" do
    user = insert(:user)
    other_token = Phoenix.Token.sign(DirmoonWeb.Endpoint, "user auth", user.id)

    assert WelcomeEmailToken.verify(other_token) == :error
  end
end
