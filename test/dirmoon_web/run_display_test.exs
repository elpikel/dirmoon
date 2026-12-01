defmodule DirmoonWeb.RunDisplayTest do
  use Dirmoon.DataCase, async: true

  alias Dirmoon.Competition.SerpAssessment
  alias Dirmoon.Research.Run
  alias Dirmoon.Research.RunStep
  alias DirmoonWeb.RunDisplay

  test "every run status has a label" do
    for status <- Run.statuses() do
      assert is_binary(RunDisplay.status_label(status))
    end
  end

  test "every Mode has a label" do
    for mode <- Run.modes() do
      assert is_binary(RunDisplay.mode_label(mode))
    end
  end

  test "every Step status has a label" do
    for status <- RunStep.statuses() do
      assert is_binary(RunDisplay.step_status_label(status))
    end
  end

  test "a Phrase whose competition was not checked reads muted" do
    assert RunDisplay.verdict_class(nil) == "text-on-app-muted"
  end

  test "every competition verdict has a colour" do
    for verdict <- SerpAssessment.verdicts() do
      assert is_binary(RunDisplay.verdict_class(verdict))
    end
  end

  test "the market and location read the country and language names stored on the run" do
    run =
      build(:run,
        country_code: "BR",
        country_name: "Brazil",
        language_code: "pt",
        language_name: "Portuguese",
        city: "Recife"
      )

    assert RunDisplay.market(run) == "Recife, Brazil · Portuguese"
    assert RunDisplay.market(%{run | city: nil}) == "Brazil · Portuguese"
    assert RunDisplay.location(run) == "Recife, Brazil"
    assert RunDisplay.location(%{run | city: nil}) == "Brazil"
  end

  test "a whole-world run reads as the whole world in its market, location and eyebrow line" do
    run = build(:whole_world_run, description: "Kayak rental. Guided trips.", language_name: "English")

    assert RunDisplay.market(run) == "Whole world · English"
    assert RunDisplay.location(run) == "Whole world"
    assert RunDisplay.context_line(run) == "Kayak rental · Whole world"
  end

  test "the place a run is judged on reads as the words after People" do
    run = build(:run, country_name: "Poland", city: "Toruń")

    assert RunDisplay.place_phrase(:city, run) == "in Toruń"
    assert RunDisplay.place_phrase(:country, run) == "in Poland"
    assert RunDisplay.place_phrase(:world, build(:whole_world_run)) == "worldwide"
  end

  test "a country the run is judged on takes the where English needs it, and a city never does" do
    assert RunDisplay.place_phrase(:country, build(:run, country_name: "United States")) == "in the United States"
    assert RunDisplay.place_phrase(:country, build(:run, country_name: "Netherlands")) == "in the Netherlands"
    assert RunDisplay.place_phrase(:country, build(:run, country_name: "Poland")) == "in Poland"

    assert RunDisplay.place_phrase(:city, build(:run, country_name: "United States", city: "United City")) ==
             "in United City"
  end

  test "a whole-world run's note names the country its first pages are read from; a country run has none" do
    assert RunDisplay.whole_world_note(build(:whole_world_run, first_page_country_name: "United States")) ==
             "Searches are counted worldwide. The first 10 results Google shows are the ones people in the United States see."

    assert RunDisplay.whole_world_note(build(:whole_world_run, first_page_country_name: "Poland")) ==
             "Searches are counted worldwide. The first 10 results Google shows are the ones people in Poland see."

    assert RunDisplay.whole_world_note(build(:run)) == nil
  end

  test "a country's name takes the where English needs it after in" do
    assert RunDisplay.country_in_sentence("United Kingdom") == "the United Kingdom"
    assert RunDisplay.country_in_sentence("Czech Republic") == "the Czech Republic"
    assert RunDisplay.country_in_sentence("Cayman Islands") == "the Cayman Islands"
    assert RunDisplay.country_in_sentence("Netherlands") == "the Netherlands"
    assert RunDisplay.country_in_sentence("Brazil") == "Brazil"
  end

  test "the stored country names that need the in a sentence take it, and those that don't stay bare" do
    assert RunDisplay.country_in_sentence("United States") == "the United States"
    assert RunDisplay.country_in_sentence("United Arab Emirates") == "the United Arab Emirates"
    assert RunDisplay.country_in_sentence("Philippines") == "the Philippines"
    assert RunDisplay.country_in_sentence("Maldives") == "the Maldives"
    assert RunDisplay.country_in_sentence("Dominican Republic") == "the Dominican Republic"
    assert RunDisplay.country_in_sentence("Solomon Islands") == "the Solomon Islands"
    assert RunDisplay.country_in_sentence("Czechia") == "Czechia"
  end

  test "a country named as a Republic of something takes the" do
    assert RunDisplay.country_in_sentence("Democratic Republic of the Congo") ==
             "the Democratic Republic of the Congo"

    assert RunDisplay.country_in_sentence("Republic of the Congo") == "the Republic of the Congo"
  end

  test "islands named with an aside in brackets take the, keeping the aside" do
    assert RunDisplay.country_in_sentence("Falkland Islands (Islas Malvinas)") ==
             "the Falkland Islands (Islas Malvinas)"

    assert RunDisplay.country_in_sentence("Cocos (Keeling) Islands") == "the Cocos (Keeling) Islands"
  end

  test "the French Southern and Antarctic Lands take the" do
    assert RunDisplay.country_in_sentence("French Southern and Antarctic Lands") ==
             "the French Southern and Antarctic Lands"
  end

  test "a country name that already starts with The keeps one article, in lower case" do
    assert RunDisplay.country_in_sentence("The Bahamas") == "the Bahamas"
    assert RunDisplay.country_in_sentence("The Gambia") == "the Gambia"
  end

  test "a country's name shown on its own keeps its stored form, article and all" do
    run = build(:run, country_name: "The Bahamas", language_name: "English", city: nil)

    assert RunDisplay.market(run) == "The Bahamas · English"
    assert RunDisplay.location(run) == "The Bahamas"
    assert RunDisplay.place_phrase(:country, run) == "in the Bahamas"
  end

  test "the short description is the description's first sentence" do
    assert RunDisplay.short_description("Hotel dla psów. Spacery i opieka.") == "Hotel dla psów"
    assert RunDisplay.short_description("Hotel dla psów!\nSpacery") == "Hotel dla psów"
  end

  test "a first sentence longer than 48 characters is cut at a word boundary with an ellipsis" do
    description = "Wypożyczalnia rowerów cargo z dostawą pod same drzwi klienta w całym mieście. Reszta."

    assert RunDisplay.short_description(description) == "Wypożyczalnia rowerów cargo z dostawą pod same…"
  end

  test "a run whose Step 7 has finished leads to its results" do
    run =
      insert(:run, status: :running, steps: 1..7 |> Map.new(&{&1, :done}) |> Map.put(8, :running) |> build_run_steps())

    assert RunDisplay.path(run) == "/app/runs/#{run.id}/results"
  end

  test "a run before Step 7 has finished leads to the run screen" do
    run = insert(:run, status: :failed, steps: build_run_steps(%{1 => :done, 2 => :failed}))

    assert RunDisplay.path(run) == "/app/runs/#{run.id}"
  end

  test "the first mention of Google's first page says what it is, once, and other text is left alone" do
    assert RunDisplay.explain_first_page("Most of Google's first page is blogs; Google's first page changes.") ==
             "Most of Google's first page (the first 10 results it shows) is blogs; Google's first page changes."

    assert RunDisplay.explain_first_page("Almost nobody searches for it.") == "Almost nobody searches for it."

    assert RunDisplay.explain_first_page("Of 20 results on Google's first pages: 12 are blogs.") ==
             "Of 20 results on Google's first pages: 12 are blogs."
  end
end
