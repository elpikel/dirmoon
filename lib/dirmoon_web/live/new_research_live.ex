defmodule DirmoonWeb.NewResearchLive do
  @moduledoc """
  Screen 1, New research (`/app/research/new`): a tool view in the app shell,
  no pitch (the owner moved the reference's hero and "how it works" to the
  landing page only). The prompt box that starts a Research Run in the
  User's Account and three example prompts, beside the Account's five latest
  runs. The Market is chosen from the stored
  country and language lists (`Dirmoon.Markets`), starting from the latest
  run's Market (the United States in English for a first run). The country
  list starts with "Whole world" (no country): the city is then hidden and
  any city dropped, and a hint says that searches are counted worldwide and
  from which country Google's first page is read (`Dirmoon.Markets`). When
  no list can be loaded the screen says why and can't start a run. The status row says what the run will do
  (`Dirmoon.Research.NewRunStatusLine`). See `docs/design/README.md`
  section 8.3.

  The status row's note says how many researches the Account has left
  (`Dirmoon.Billing.researches_left/1`), and nothing for an Account with
  Unpaid Access. With none left the action line says so and its one lime
  button links to the Billing screen in place of the start button; the form stays fillable, and a submit crafted anyway
  starts no run and shows the same line. The count is read on mount only.

  Every research started here is a New Idea, validated from its description
  only: the form asks for no website, and a Mode or domain in the params is
  ignored.
  """
  use DirmoonWeb, :live_view

  alias Dirmoon.Billing
  alias Dirmoon.Markets
  alias Dirmoon.Research
  alias Dirmoon.Research.NewRunStatusLine
  alias Dirmoon.Research.Run
  alias DirmoonWeb.RunDisplay

  @recent_runs_count 5
  @whole_world_option {"Whole world", ""}

  @other_country_names %{
    "AE" => "UAE Emirates",
    "CI" => "Ivory Coast",
    "CZ" => "Czech Republic Czechia",
    "GB" => "UK England Scotland Wales Northern Ireland Great Britain",
    "KR" => "South Korea",
    "MM" => "Burma",
    "NL" => "Holland",
    "TR" => "Turkey Türkiye",
    "US" => "USA America"
  }
  @mode :new_idea
  @nothing_asked [city_matches: [], city_problem: nil]

  @example_prompts [
    %{
      label: "Coffee roastery with delivery",
      description:
        "A coffee roastery that ships across the country. Freshly roasted beans, a subscription every two weeks and coffee for offices."
    },
    %{
      label: "Mobile bike repair",
      description:
        "Bike repair that comes to the customer. Check-ups, repairs and getting a bike ready for the season without leaving home."
    },
    %{
      label: "Swimming school for adults",
      description:
        "A swimming school for adults. Learning from scratch in small groups, classes in the evenings and at weekends, also for people who are afraid of water."
    }
  ]

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      active={:new_research}
      context="new research"
      note={researches_left_note(@researches_left)}
    >
      <:status><span id="new-research-status-line">{@status_line}</span></:status>
      <div id="new-research" class="flex grow flex-col min-[1080px]:flex-row">
        <div
          id="new-research-tool"
          class="flex min-w-0 flex-col min-[1080px]:flex-[3_1_0%] gap-5 border-app-line px-7 pt-6 pb-8 max-sm:px-4 min-[1080px]:border-r max-[1079px]:border-b"
        >
          <h1 id="new-research-heading" class="sr-only">New research</h1>
          <.form
            for={@form}
            id="research-form"
            phx-change="validate"
            phx-submit="start"
            class="w-full max-w-[900px]"
          >
            <.prompt_box
              id="research-prompt-box"
              surface="app"
              class="flex flex-col transition-colors duration-150 has-[#research-description:focus-visible]:border-on-app-2 [&>:last-child]:rounded-b-[calc(var(--radius-prompt)-1px)]"
            >
              <div
                id="research-description-field"
                class="flex flex-col gap-2.5 px-[26px] pt-6 pb-[18px] max-sm:px-5 *:mb-0"
              >
                <label for="research-description" class={field_label_class()}>
                  Your business or idea
                </label>
                <.input
                  field={@form[:description]}
                  id="research-description"
                  type="textarea"
                  surface="app"
                  rows="3"
                  phx-hook=".AutoGrow"
                  placeholder="What do you do, where and for whom?"
                  class="min-h-[92px] w-full resize-none overflow-hidden border-0 bg-transparent p-0 text-[21px] font-medium leading-[1.45] tracking-[-0.01em] text-on-app placeholder:text-on-app-muted focus-visible:outline-none"
                />
              </div>

              <div
                id="research-settings"
                class="@container flex flex-col gap-4 border-t border-app-line px-[26px] pt-[18px] pb-5 max-sm:px-5"
              >
                <div
                  id="research-fields"
                  class="grid grid-cols-1 gap-x-3 gap-y-4 @min-[520px]:grid-flow-col @min-[520px]:grid-rows-[auto_auto] @min-[520px]:auto-cols-[minmax(0,1fr)]"
                >
                  <.picker
                    :if={!@markets_problem}
                    id="research-country"
                    field={@form[:country_code]}
                    label="Country"
                    label_class={row_label_class()}
                    icon="hero-globe-alt"
                    options={@country_options}
                    input_class={row_control_class()}
                    class={row_field_class()}
                  />
                  <div
                    :if={!@whole_world?}
                    id="research-city-field"
                    class={["grid", row_field_class()]}
                  >
                    <label for="research-city" class={row_label_class()}>City (optional)</label>
                    <div class="relative">
                      <.icon
                        name="hero-map-pin"
                        class="pointer-events-none absolute top-[15px] left-3 size-3.5 text-on-app-muted"
                      />
                      <.input
                        field={@form[:city]}
                        id="research-city"
                        type="text"
                        surface="app"
                        placeholder="Any city"
                        autocomplete="address-level2"
                        class={[row_control_class(), "w-full pr-3 pl-8 placeholder:text-on-app-muted"]}
                      />
                    </div>
                  </div>
                  <.picker
                    :if={!@markets_problem}
                    id="research-language"
                    field={@form[:language_code]}
                    label="Language people search in"
                    label_class={row_label_class()}
                    icon="hero-language"
                    options={@language_options}
                    input_class={row_control_class()}
                    class={row_field_class()}
                  />
                </div>
                <div
                  :if={@city_matches != []}
                  id="research-city-matches"
                  role="group"
                  aria-labelledby="research-city-matches-label"
                  class="flex flex-col gap-2.5 rounded-control border border-app-line-strong bg-app-field px-3.5 py-3"
                >
                  <p
                    id="research-city-matches-label"
                    role="status"
                    class="m-0 flex items-start gap-2 text-sm leading-normal text-on-app"
                  >
                    <.icon name="hero-map-pin" class="mt-0.5 size-4 shrink-0 text-on-app-muted" />
                    <span>More than one place has this name. Which one do you mean?</span>
                  </p>
                  <div class="flex flex-wrap gap-2">
                    <.chip
                      :for={match <- @city_matches}
                      id={"research-city-match-#{match.location_code}"}
                      phx-click="choose_city"
                      phx-value-code={match.location_code}
                    >
                      {match.name}
                    </.chip>
                  </div>
                </div>
                <p
                  :if={@city_problem}
                  id="research-city-problem"
                  role="alert"
                  class="m-0 flex items-start gap-2 text-sm leading-normal text-on-app"
                >
                  <.icon name="hero-exclamation-circle" class="mt-0.5 size-5 shrink-0 text-app-warn" />
                  <span>{@city_problem}</span>
                </p>
                <p
                  :if={!@markets_problem}
                  id="research-language-hint"
                  class="m-0 flex items-start gap-2 text-sm leading-normal text-on-app-2"
                >
                  <.icon name="hero-language" class="mt-0.5 size-4 shrink-0 text-on-app-muted" />
                  <span>
                    I'll look for searches in {language_in_sentence(
                      @language_options,
                      @form[:language_code].value
                    )}, whatever language you describe the business in. Pick the language your customers type into Google.
                  </span>
                </p>
                <p
                  :if={@whole_world? and !@markets_problem}
                  id="research-world-hint"
                  class="m-0 flex items-start gap-2 text-sm leading-normal text-on-app-2"
                >
                  <.icon name="hero-globe-alt" class="mt-0.5 size-4 shrink-0 text-on-app-muted" />
                  <span>
                    Whole world. I'll count searches worldwide. Google shows different results in each country, so I'll look at the first 10 results Google shows people in {RunDisplay.country_in_sentence(
                      @first_page_country_name
                    )}.
                  </span>
                </p>
                <div
                  id="research-actions"
                  class="flex flex-wrap items-center justify-end gap-x-4 gap-y-3"
                >
                  <p
                    :if={@researches_left == 0}
                    id="no-researches-left"
                    role="status"
                    class="m-0 mr-auto flex items-center gap-2 text-sm leading-normal text-on-app max-sm:w-full"
                  >
                    <.icon name="hero-exclamation-circle" class="size-5 shrink-0 text-app-warn" />
                    <span>You have no research left.</span>
                  </p>
                  <.button
                    :if={@researches_left == 0}
                    id="buy-research"
                    variant="lime"
                    size="large"
                    navigate={~p"/app/billing"}
                    class="flex-none px-[22px] text-base max-sm:w-full"
                  >
                    Buy a research to start <.icon name="hero-arrow-right" class="size-[18px]" />
                  </.button>
                  <.button
                    :if={@researches_left != 0}
                    id="start-research"
                    variant="lime"
                    size="large"
                    type="submit"
                    disabled={@markets_problem != nil}
                    phx-disable-with="Starting…"
                    class="flex-none px-[22px] text-base max-sm:w-full"
                  >
                    Start research <.icon name="hero-arrow-right" class="size-[18px]" />
                  </.button>
                </div>
              </div>
              <p
                :if={@markets_problem}
                id="markets-unavailable"
                role="alert"
                class="m-0 flex items-start gap-2 border-t border-app-line px-[26px] py-3.5 text-sm leading-normal text-on-app max-sm:px-5"
              >
                <.icon name="hero-exclamation-circle" class="mt-0.5 size-5 shrink-0 text-app-warn" />
                {@markets_problem}
              </p>
            </.prompt_box>
          </.form>

          <div class="flex max-w-[900px] flex-wrap items-center gap-x-2.5 gap-y-2">
            <span class="text-[13px] text-on-app-muted">Or start from an example:</span>
            <.chip
              :for={{example, number} <- Enum.with_index(@example_prompts, 1)}
              id={"example-prompt-#{number}"}
              phx-click="use_example"
              phx-value-number={number}
            >
              {example.label}
            </.chip>
          </div>
        </div>

        <section
          id="recent-runs-column"
          aria-labelledby="recent-runs-heading"
          class="flex min-w-0 flex-col min-[1080px]:flex-[2_1_0%] gap-3 px-5 pt-6 pb-8 max-sm:px-4"
        >
          <h2
            id="recent-runs-heading"
            class="m-0 font-mono text-[11px] font-normal uppercase tracking-[0.08em] text-on-app-muted"
          >
            Recent research
          </h2>
          <ul
            id="recent-runs"
            phx-update="stream"
            class="m-0 flex list-none flex-col rounded-tile border border-app-line-strong p-0"
          >
            <li
              id="recent-runs-empty"
              class="hidden px-[18px] py-4 text-sm leading-normal text-on-app-2 only:block"
            >
              No research yet. Start with the description on the left.
            </li>
            <li
              :for={{dom_id, row} <- @streams.recent_runs}
              id={dom_id}
              data-status={row.status}
              class="border-t border-app-line-strong first:border-t-0"
            >
              <.link
                navigate={row.path}
                class="flex min-h-target-min flex-col gap-1.5 px-[18px] py-3.5 text-on-app no-underline transition-colors duration-150 hover:bg-app-selected focus-visible:bg-app-selected focus-visible:outline-none"
              >
                <span class="text-sm font-medium">{row.short_description}</span>
                <span class="flex flex-wrap items-center gap-x-4 gap-y-1 font-mono text-[11px] text-on-app-muted">
                  <.run_status id={"#{dom_id}-status"} status={row.status} label={row.status_label} />
                  <span>{row.date}</span>
                </span>
              </.link>
            </li>
          </ul>
          <.link
            id="all-runs-link"
            navigate={~p"/app/runs"}
            class="inline-flex min-h-target-min items-center gap-1.5 self-start text-sm font-medium text-on-app-2 no-underline transition-colors duration-150 hover:text-on-app"
          >
            All results <.icon name="hero-arrow-right-mini" class="size-4" />
          </.link>
        </section>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".AutoGrow">
        export default {
          mounted() {
            this.resize()
            this.el.addEventListener("input", () => this.resize())
          },
          updated() {
            this.resize()
          },
          resize() {
            this.el.style.height = "auto"
            this.el.style.height = `${this.el.scrollHeight}px`
          }
        }
      </script>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    %{current_scope: scope} = socket.assigns
    recent_runs = Research.list_runs(scope, @recent_runs_count)
    initial_params = new_idea_params(default_market_params(recent_runs))
    changeset = Research.change_run(scope, initial_params)

    {:ok,
     socket
     |> assign(
       page_title: "New research",
       example_prompts: @example_prompts,
       params: initial_params,
       researches_left: Billing.researches_left(scope),
       city_matches: [],
       city_problem: nil,
       chosen_city: nil
     )
     |> assign_market_options()
     |> assign_form(changeset)
     |> stream_configure(:recent_runs, dom_id: &"recent-run-#{&1.id}")
     |> stream(:recent_runs, Enum.map(recent_runs, &recent_run_row/1))}
  end

  @impl true
  def handle_event("validate", %{"run" => params}, socket) do
    {:noreply, validate(socket, params)}
  end

  def handle_event("use_example", %{"number" => number}, socket) do
    case example_description(number) do
      nil ->
        {:noreply, socket}

      description ->
        params = Map.put(socket.assigns.params, "description", description)
        {:noreply, validate(socket, params)}
    end
  end

  def handle_event("choose_city", %{"code" => code}, socket) do
    case Enum.find(socket.assigns.city_matches, &(Integer.to_string(&1.location_code) == code)) do
      nil ->
        {:noreply, socket}

      city ->
        params = Map.put(socket.assigns.params, "city", city.name)
        chosen = Map.put(city, :country_code, Map.get(params, "country_code"))

        {:noreply, socket |> validate(params) |> assign(:chosen_city, chosen)}
    end
  end

  def handle_event("start", %{"run" => form_params}, socket) do
    params = new_idea_params(form_params)

    case checked_city(socket, params) do
      {:ok, start_options} -> {:noreply, start(socket, params, start_options)}
      {:ask, asked} -> {:noreply, socket |> validate(params) |> assign(Keyword.merge(@nothing_asked, asked))}
    end
  end

  defp start(socket, params, start_options) do
    case Research.start_run(socket.assigns.current_scope, params, start_options) do
      {:ok, run} ->
        push_navigate(socket, to: ~p"/app/runs/#{run}")

      {:error, %Ecto.Changeset{} = changeset} ->
        socket |> assign(:params, params) |> assign_form(changeset)

      {:error, :no_researches_left} ->
        socket |> assign(:params, params) |> assign(:researches_left, 0)
    end
  end

  # Which city the typed name means, before a research is spent on it: a
  # name several cities share is asked about, one no city has is said so.
  # A form that can't start anyway (invalid, or no research left) is not
  # looked up: starting it says why.
  defp checked_city(socket, params) do
    %{current_scope: scope, chosen_city: chosen, researches_left: researches_left} = socket.assigns
    typed = typed_city(params)

    cond do
      typed == "" or researches_left == 0 or not Research.change_run(scope, params).valid? -> {:ok, []}
      chosen?(chosen, params) -> {:ok, [city: chosen]}
      true -> looked_up_city(typed, Map.get(params, "country_code"))
    end
  end

  defp looked_up_city(typed, country_code) do
    case Markets.cities_named(%{city: typed, country_code: country_code}) do
      {:ok, [city]} ->
        {:ok, [city: city]}

      {:ok, []} ->
        {:ask,
         city_problem:
           "I can't find a city with this name in the country you picked. Check the spelling, or clear the field to research the whole country."}

      {:ok, cities} ->
        {:ask, city_matches: cities}

      {:error, _reason} ->
        {:ask, city_problem: "I couldn't check the city just now. Try again in a moment."}
    end
  end

  defp typed_city(params), do: params |> Map.get("city", "") |> to_string() |> String.trim()

  defp chosen?(%{name: name, country_code: country_code}, params),
    do: name == typed_city(params) and country_code == Map.get(params, "country_code")

  defp chosen?(nil, _params), do: false

  defp validate(socket, form_params) do
    params = new_idea_params(form_params)

    changeset =
      socket.assigns.current_scope
      |> Research.change_run(params)
      |> Map.put(:action, :validate)

    socket
    |> forget_city_unless_same(params)
    |> assign(:params, params)
    |> assign_form(changeset)
  end

  # What was asked or said about the city holds only for that city in that
  # country: typing another, or picking another country, drops it.
  defp forget_city_unless_same(socket, params) do
    place = &{typed_city(&1), Map.get(&1, "country_code")}

    if place.(params) == place.(socket.assigns.params),
      do: socket,
      else: assign(socket, city_matches: [], city_problem: nil, chosen_city: nil)
  end

  defp assign_form(socket, changeset) do
    assign(socket,
      form: to_form(changeset),
      whole_world?: changeset |> Ecto.Changeset.get_field(:country_code) |> Run.whole_world_country_code?(),
      status_line: NewRunStatusLine.sentence(%{mode: @mode})
    )
  end

  defp researches_left_note(1), do: "1 research left"
  defp researches_left_note(count) when is_integer(count) and count > 1, do: "#{count} researches left"
  defp researches_left_note(_none_or_unlimited), do: nil

  defp recent_run_row(%Run{} = run) do
    %{
      id: run.id,
      short_description: RunDisplay.short_description(run.description),
      status: run.status,
      status_label: RunDisplay.status_label(run.status),
      date: RunDisplay.date(run),
      path: RunDisplay.path(run)
    }
  end

  defp example_description(number) do
    with {index, ""} when index >= 1 <- Integer.parse(number),
         %{description: description} <- Enum.at(@example_prompts, index - 1) do
      description
    else
      _invalid -> nil
    end
  end

  defp assign_market_options(socket) do
    with {:ok, countries} <- Markets.countries(),
         {:ok, languages} <- Markets.languages() do
      assign(socket,
        country_options: [@whole_world_option | Enum.map(countries, &country_option/1)],
        language_options: Enum.map(languages, &{&1.name, &1.language_code}),
        first_page_country_name: first_page_country_name(countries),
        markets_problem: nil
      )
    else
      {:error, reason} ->
        assign(socket,
          country_options: [],
          language_options: [],
          first_page_country_name: nil,
          markets_problem: markets_problem(reason)
        )
    end
  end

  defp markets_problem(:data_for_seo_not_configured) do
    "I can't offer countries and languages yet: the Google search data provider (DataForSEO) isn't configured. Add its login and password, then reload this page."
  end

  defp markets_problem(_reason) do
    "I couldn't load the countries and languages from the Google search data provider (DataForSEO). Reload this page in a moment."
  end

  defp country_option(%{name: name, country_code: country_code}),
    do: {name, country_code, Map.get(@other_country_names, country_code)}

  defp language_in_sentence(language_options, language_code) do
    case List.keyfind(language_options, language_code, 1) do
      {name, _language_code} -> name
      nil -> "the language you pick"
    end
  end

  defp default_market_params([%Run{country_code: country_code, language_code: language_code} | _older_runs]) do
    %{"country_code" => country_code || "", "language_code" => language_code}
  end

  defp default_market_params([]) do
    %{country_code: country_code, language_code: language_code} = Markets.default_market()
    %{"country_code" => country_code, "language_code" => language_code}
  end

  defp new_idea_params(params) do
    params
    |> Map.delete("domain")
    |> Map.put("mode", Atom.to_string(@mode))
    |> drop_city_for_whole_world()
  end

  defp drop_city_for_whole_world(params) do
    if params |> Map.get("country_code") |> Run.whole_world_country_code?(), do: Map.delete(params, "city"), else: params
  end

  defp first_page_country_name(countries) do
    first_page_country_code = Markets.first_page_country_code()
    Enum.find_value(countries, first_page_country_code, &(&1.country_code == first_page_country_code && &1.name))
  end

  defp field_label_class, do: "font-mono text-[11px] uppercase tracking-[0.1em] text-on-app-muted"

  defp row_label_class, do: [field_label_class(), "self-end text-balance"]

  defp row_field_class, do: "row-span-2 grid-rows-subgrid gap-y-1.5"

  defp row_control_class do
    "min-h-target-min rounded-control border border-app-line bg-app-field font-sans text-sm text-on-app transition-colors duration-150 hover:border-app-line-strong focus:border-on-app-2 focus:outline-none"
  end
end
