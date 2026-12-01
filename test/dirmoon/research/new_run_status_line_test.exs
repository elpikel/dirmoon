defmodule Dirmoon.Research.NewRunStatusLineTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Research.NewRunStatusLine

  test "for a new idea it promises to research the business idea" do
    assert NewRunStatusLine.sentence(%{mode: :new_idea}) ==
             "I'll research your business idea, so you can decide with confidence."
  end

  test "for an existing site it asks for the domain and promises current positions" do
    assert NewRunStatusLine.sentence(%{mode: :existing_site}) ==
             "Give the site's domain and I'll also check which searches it already shows up for."
  end

  test "with no Mode chosen it reads as a new idea" do
    assert NewRunStatusLine.sentence(%{mode: nil}) == NewRunStatusLine.sentence(%{mode: :new_idea})
  end
end
