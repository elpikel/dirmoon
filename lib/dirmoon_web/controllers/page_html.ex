defmodule DirmoonWeb.PageHTML do
  @moduledoc """
  The landing page rendered by `DirmoonWeb.PageController`, and its two
  sign-up forms, `:hero` and `:closing`, also re-rendered by
  `DirmoonWeb.SignUpController` when a sign-up fails. The landing page shows
  no flash notices: what a form has to say is shown in the form.

  The landing page is in English, like the whole app (the audience is
  global). It names no example business and shows no example figures.

  Plausible counts, besides page views, the named events of
  `analytics_event/2` (Sign Up on both forms, Sign In, Pricing and Guides in
  the top bar, Sample Report on the two links to the sample report) and a Scroll
  event the first time each `data-track-section` comes into view (`assets/js/track_sections.js`, which reads the event's name
  from the hero's `data-scroll-event`, rendered by `analytics_event_name/1`);
  see the README.

  The nav and the journey link to the sample report
  (`DirmoonWeb.SampleReportController`) and the nav to the guides
  (`DirmoonWeb.GuideController`); their pages use the same menu,
  `site_nav/1`.

  The pricing section shows the two ways to pay, one research and the
  Bundle, each paid once. Every price and number in it
  comes from `Dirmoon.Billing.offer/0` (the `Dirmoon.Billing` config) and
  its words from `DirmoonWeb.OfferDisplay`, as on the Billing screen; paying
  happens later, on Stripe, once signed in.

  See the `page_html` directory for all templates available.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Billing
  alias DirmoonWeb.OfferDisplay

  embed_templates "page_html/*"

  @sign_up_form_names [:hero, :closing]
  @analytics_events %{
    sign_up: "Sign Up",
    sign_in: "Sign In",
    pricing: "Pricing",
    scroll: "Scroll",
    sample_report: "Sample Report",
    how_it_works: "How It Works",
    guides: "Guides"
  }

  @page_title "Validate your business idea with Google search data"
  @meta_description "Niche finder: test a business idea with real monthly search volume and keyword competition."

  @doc """
  Returns the assigns the landing page template needs: the given sign-up
  forms, the page title and what search engines and link previews read (the
  description, the page's one address, the structured data).
  """
  def landing_assigns(sign_up_forms) do
    [
      sign_up_forms: sign_up_forms,
      page_title: @page_title,
      meta_description: @meta_description,
      canonical_url: url(~p"/"),
      share_image_alt: "dirmoon: validate your business idea before you build it.",
      structured_data: structured_data()
    ]
  end

  # What the landing page tells search engines it is: the site and who runs
  # it. Only what the page itself says; no price, rating or address.
  defp structured_data do
    home = url(~p"/")

    %{
      "@context" => "https://schema.org",
      "@graph" => [
        %{
          "@type" => "WebSite",
          "@id" => home <> "#website",
          "url" => home,
          "name" => "dirmoon",
          "description" => @meta_description,
          "inLanguage" => "en",
          "publisher" => %{"@id" => home <> "#organization"}
        },
        %{
          "@type" => "Organization",
          "@id" => home <> "#organization",
          "url" => home,
          "name" => "dirmoon",
          "logo" => url(~p"/apple-touch-icon.png")
        }
      ]
    }
  end

  @doc """
  Returns an empty form for each landing sign-up form, keyed by its name.
  """
  def sign_up_forms do
    Map.new(@sign_up_form_names, &{&1, to_form(%{}, as: :user)})
  end

  @doc """
  Returns the landing sign-up forms with the submitted one filled in again
  and the given message under its email field, so only that form shows the
  submitted email and what went wrong.
  """
  def sign_up_forms(submitted_form_name, user_params, email_error) when submitted_form_name in @sign_up_form_names do
    Map.put(sign_up_forms(), submitted_form_name, to_form(user_params, as: :user, errors: [email: {email_error, []}]))
  end

  @doc """
  Returns the sign-up form named by the hidden `form` field, the hero form
  when it names none.
  """
  def submitted_sign_up_form_name("closing"), do: :closing
  def submitted_sign_up_form_name(_form_field), do: :hero

  @doc """
  Returns the landing page path that scrolls to the given sign-up form's
  section.
  """
  def sign_up_form_path(:hero), do: ~p"/"
  def sign_up_form_path(:closing), do: ~p"/" <> "#closing"

  @doc """
  Returns the confirmation shown after a sign-up, identical for new emails and
  emails that already have a User.
  """
  def sign_up_confirmation_message(email), do: "We sent a sign-in link to #{email}. Check your inbox."

  @doc """
  The site's menu, the same on the landing page, the sample report's pages
  and the guides: "How it works" and "Pricing" (sections of the landing
  page), the sample report, the guides, and "Sign in". On the landing page
  the two section links stay on the page and are marked current while their
  section is chosen or on screen (`assets/js/nav_sections.js`); on the
  sample report's pages and on the guides, their own link is the current
  page.

      <.site_nav current={:landing} />
  """
  attr :current, :atom, required: true, values: [:landing, :sample_report, :guides]

  def site_nav(assigns) do
    assigns =
      assign(assigns,
        on_landing?: assigns.current == :landing,
        place: site_nav_place(assigns.current)
      )

    ~H"""
    <.link
      id="how-it-works-link"
      href={if(@on_landing?, do: "#journey", else: ~p"/" <> "#journey")}
      data-nav-section={@on_landing? && "journey"}
      class={[site_nav_link_class(), analytics_event(:how_it_works, place: @place)]}
    >
      How it works
    </.link>
    <.link
      id="sample-report-link"
      href={DirmoonWeb.SampleReportController.first_sample_path()}
      aria-current={@current == :sample_report && "page"}
      class={[site_nav_link_class(), analytics_event(:sample_report, place: @place)]}
    >
      Sample validation report
    </.link>
    <.link
      id="guides-link"
      href={~p"/guides"}
      aria-current={@current == :guides && "page"}
      class={[site_nav_link_class(), analytics_event(:guides, place: @place)]}
    >
      Guides
    </.link>
    <.link
      id="pricing-link"
      href={if(@on_landing?, do: "#pricing", else: ~p"/" <> "#pricing")}
      data-nav-section={@on_landing? && "pricing"}
      class={[site_nav_link_class(), analytics_event(:pricing, place: @place)]}
    >
      Pricing
    </.link>
    <.button
      id="sign-in-link"
      variant="dark"
      href={~p"/users/log-in"}
      class={analytics_event(:sign_in, place: @place)}
    >
      Sign in
    </.button>
    """
  end

  # Where a menu click happened, for the events Plausible counts.
  defp site_nav_place(:landing), do: "nav"
  defp site_nav_place(:sample_report), do: "sample-report"
  defp site_nav_place(:guides), do: "guides"

  defp site_nav_link_class,
    do: "inline-flex min-h-target-min items-center text-body no-underline transition-colors duration-150 hover:text-ink"

  attr :name, :atom, required: true, values: @sign_up_form_names

  attr :form, Phoenix.HTML.Form, required: true
  attr :confirmation, :string, default: nil, doc: "shown in place of the form after a sign-up"

  defp sign_up_form(%{confirmation: confirmation} = assigns) when is_binary(confirmation) do
    ~H"""
    <.prompt_box
      id={"sign-up-confirmation-#{@name}"}
      role="status"
      class="flex w-full max-w-[640px] items-center justify-center gap-3 px-6 py-5 text-[17px] font-medium text-ink"
    >
      <.icon name="hero-envelope" class="size-5 shrink-0" />
      <span>{@confirmation}</span>
    </.prompt_box>
    """
  end

  defp sign_up_form(assigns) do
    assigns = assign(assigns, :email_input_id, "sign-up-#{assigns.name}-email")

    ~H"""
    <.form
      for={@form}
      id={"sign-up-form-#{@name}"}
      action={~p"/sign-up"}
      method="post"
      class={[
        "flex w-full max-w-[640px] flex-col items-center gap-4 text-left",
        analytics_event(:sign_up, form: @name)
      ]}
    >
      <input type="hidden" name="form" value={@name} />
      <.prompt_box class={[
        "flex w-full items-center gap-2 p-2 pl-4 sm:gap-3 sm:p-3 sm:pl-5",
        "has-[input:focus-visible]:outline-2 has-[input:focus-visible]:outline-offset-4 has-[input:focus-visible]:outline-ink"
      ]}>
        <label for={@email_input_id} class="sr-only">Email address</label>
        <div class="min-w-0 flex-1 *:mb-0">
          <.input
            field={@form[:email]}
            id={@email_input_id}
            type="email"
            placeholder="you@company.com"
            autocomplete="email"
            spellcheck="false"
            required
            class="min-h-11 w-full border-0 bg-transparent p-0 text-[16px] font-medium sm:min-h-12 sm:text-[19px] tracking-[-0.01em] text-ink placeholder:text-body-muted focus-visible:outline-none"
          />
        </div>
        <.button
          variant="dark"
          size="large"
          type="submit"
          class="flex-none max-sm:min-h-11 max-sm:px-3.5"
        >
          Create account
        </.button>
      </.prompt_box>
    </.form>
    """
  end

  attr :id, :string, required: true

  defp journey(assigns) do
    ~H"""
    <div id={@id} class="relative mx-auto w-full max-w-[760px] text-left">
      <div
        data-part="flight-path"
        aria-hidden="true"
        class="pointer-events-none absolute inset-y-0 left-0 w-14 max-sm:hidden"
      >
        <div class="absolute inset-y-0 left-1/2 -translate-x-1/2 border-l-[3px] border-dotted border-accent">
        </div>
      </div>

      <ol class="m-0 flex list-none flex-col gap-12 p-0 pb-4 sm:gap-20 sm:pl-[88px]">
        <.journey_stop
          id={"#{@id}-launch"}
          section="journey-launch"
          number="01"
          marker="launch"
          title="How do I validate my business idea?"
        >
          <:lead>
            Describe your business idea in one sentence. dirmoon checks it against what people really search for on Google.
          </:lead>
        </.journey_stop>

        <.journey_stop
          id={"#{@id}-demand"}
          section="journey-demand"
          number="02"
          title="How do I know if people are searching for my business idea?"
        >
          <:lead>
            dirmoon shows how many times a month people search for your business idea on Google.
          </:lead>
        </.journey_stop>

        <.journey_stop
          id={"#{@id}-click-price"}
          section="journey-click-price"
          number="03"
          title="What would a Google Ads click cost for my idea?"
        >
          <:lead>
            dirmoon shows what businesses pay Google for one ad click. A high price means a customer is worth money.
          </:lead>
        </.journey_stop>

        <.journey_stop
          id={"#{@id}-competition"}
          section="journey-competition"
          number="04"
          title="Who shows up first on Google, and is the competition too strong?"
        >
          <:lead>
            dirmoon lists every site on Google's first page, the first 10 results it shows, and tells you how hard it is to get there.
          </:lead>
        </.journey_stop>

        <.journey_stop
          id={"#{@id}-competitor-prices"}
          section="journey-competitor-prices"
          number="05"
          title="What do my competitors charge?"
        >
          <:lead>
            Ask, and dirmoon opens your competitors' pages and lists the prices they publish, each with a link.
          </:lead>
        </.journey_stop>

        <.journey_stop
          id={"#{@id}-arrival"}
          section="journey-arrival"
          number="06"
          marker="arrival"
          title="What are my chances of a successful business?"
        >
          <:lead>
            dirmoon gives you a plain answer: people search for this, they search but not many, or almost nobody does. It tells you what to go for, what is harder and what to skip.
          </:lead>
        </.journey_stop>
      </ol>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :number, :string, required: true
  attr :title, :string, required: true
  attr :section, :string, required: true, doc: "its name in the Scroll event (`data-track-section`)"

  attr :marker, :string,
    default: "question",
    values: ~w(launch question arrival),
    doc: "launch is the launch pad, arrival the destination flag, question every stop between"

  slot :lead, required: true

  defp journey_stop(assigns) do
    ~H"""
    <li id={@id} data-part="step" data-track-section={@section} class="flex flex-col gap-4">
      <div class="flex flex-col gap-3">
        <div class="relative">
          <.journey_marker number={@number} kind={@marker} />
          <h3 class="m-0 text-[clamp(22px,2.4vw,30px)] leading-[1.1] font-extrabold tracking-[-0.03em] text-balance text-ink">
            {@title}
          </h3>
        </div>
        <p
          data-part="lead"
          class="m-0 max-w-[640px] text-[16px] leading-normal text-body sm:text-[17px]"
        >
          {render_slot(@lead)}
        </p>
      </div>
    </li>
    """
  end

  attr :number, :string, required: true
  attr :kind, :string, required: true

  defp journey_marker(assigns) do
    ~H"""
    <div
      data-part="marker"
      data-marker={@kind}
      class="mb-3 flex sm:absolute sm:-top-1 sm:-left-[88px] sm:mb-0 sm:w-14 sm:justify-center"
    >
      <span
        data-part="number"
        class={[
          "flex size-9 items-center justify-center rounded-pill font-mono text-xs font-semibold tracking-[0.05em]",
          marker_class(@kind)
        ]}
      >
        {@number}
      </span>
    </div>
    """
  end

  attr :id, :string, required: true

  defp pricing_section(assigns) do
    offer = Billing.offer()

    assigns =
      assign(assigns,
        single_research: OfferDisplay.single_research(offer),
        bundle: OfferDisplay.bundle(offer)
      )

    ~H"""
    <div
      id={"#{@id}-options"}
      class="grid w-full max-w-[760px] gap-12 sm:grid-cols-2 sm:gap-0 sm:divide-x sm:divide-line"
    >
      <.pricing_option id={"#{@id}-single-research"} option={@single_research} />
      <.pricing_option id={"#{@id}-bundle"} option={@bundle} />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :option, :map, required: true, doc: "a way to pay from `DirmoonWeb.OfferDisplay`"

  defp pricing_option(assigns) do
    ~H"""
    <article id={@id} class="flex flex-col items-center gap-3 sm:px-8">
      <p class="m-0 flex flex-col items-center gap-1">
        <span
          id={"#{@id}-price"}
          class="text-[clamp(50px,5.8vw,72px)] leading-none font-extrabold tracking-[-0.045em] text-ink"
        >
          {@option.price}
        </span>
        <span data-part="price-note" class="text-[15px] text-body">{@option.price_note}</span>
      </p>
      <h3 class="m-0 text-[clamp(22px,2.4vw,30px)] leading-[1.1] font-extrabold tracking-[-0.03em] text-ink">
        {@option.summary}
      </h3>
      <p id={"#{@id}-validity"} class="m-0 text-[16px] text-body">{@option.validity}</p>
    </article>
    """
  end

  @doc """
  The classes that make Plausible count a click on a link, or the submit of
  a form, as a named event (its tagged-events script): `event` is one of
  #{inspect(Map.keys(@analytics_events))}, `properties` its custom properties.
  A class can't hold a space, so spaces in names and values become `+`.

      iex> DirmoonWeb.PageHTML.analytics_event(:sign_in, place: "nav")
      "plausible-event-name=Sign+In plausible-event-place=nav"

      iex> DirmoonWeb.PageHTML.analytics_event(:sign_up, form: "top bar")
      "plausible-event-name=Sign+Up plausible-event-form=top+bar"
  """
  def analytics_event(event, properties) do
    Enum.join(
      ["plausible-event-name=#{class_safe(analytics_event_name(event))}"] ++
        Enum.map(properties, fn {key, value} -> "plausible-event-#{key}=#{class_safe(value)}" end),
      " "
    )
  end

  @doc """
  The name Plausible counts `event` under.

      iex> DirmoonWeb.PageHTML.analytics_event_name(:scroll)
      "Scroll"
  """
  def analytics_event_name(event), do: Map.fetch!(@analytics_events, event)

  defp class_safe(value), do: value |> to_string() |> String.replace(" ", "+")

  defp marker_class("question"), do: "border-2 border-accent bg-ink text-accent"
  defp marker_class(_launch_or_arrival), do: "bg-accent text-ink ring-2 ring-ink"
end
