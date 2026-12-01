defmodule Dirmoon.Competition.SerpAssessmentTest do
  use ExUnit.Case, async: true

  alias Dirmoon.Competition.SerpAssessment

  test "the direct competitor is one of the Page Types" do
    assert SerpAssessment.direct_competitor() == :direct_competitor
    assert SerpAssessment.direct_competitor() in SerpAssessment.page_types()
  end

  test "the weak Page Types are blogs, forums and directories, never a direct competitor" do
    assert Enum.sort(SerpAssessment.weak_page_types()) == [:blog, :directory, :forum]
    assert Enum.all?(SerpAssessment.weak_page_types(), &(&1 in SerpAssessment.page_types()))
    refute SerpAssessment.direct_competitor() in SerpAssessment.weak_page_types()
  end

  test "the weak Page Types are named in one list, joined by and or or" do
    assert SerpAssessment.weak_page_types_phrase(:and, :plural) == "guides, blogs, forums and business directories"
    assert SerpAssessment.weak_page_types_phrase(:or, :plural) == "guides, blogs, forums or business directories"
    assert SerpAssessment.weak_page_types_phrase(:or, :singular) == "guide, blog, forum or business directory"
  end

  test "the weak Page Types list names every weak Page Type and no other" do
    for {conjunction, number, names} <- [
          {:and, :plural, SerpAssessment.page_type_plurals()},
          {:or, :plural, SerpAssessment.page_type_plurals()},
          {:or, :singular, SerpAssessment.page_type_names()}
        ] do
      phrase = SerpAssessment.weak_page_types_phrase(conjunction, number)

      for {page_type, name} <- names do
        words = String.split(name, [" and ", " or "])

        if page_type in SerpAssessment.weak_page_types() do
          assert Enum.all?(words, &String.contains?(phrase, &1)), "#{page_type} is missing from #{inspect(phrase)}"
        else
          refute Enum.any?(words, &String.contains?(phrase, &1)), "#{page_type} is in #{inspect(phrase)}"
        end
      end
    end
  end
end
