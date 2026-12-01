defmodule DirmoonWeb.UI do
  @moduledoc """
  dirmoon's design-system function components, from `docs/design/README.md`
  section 8.2.

  Every colour, font, radius and the shadows come from the token utilities mapped
  in `assets/css/app.css` (values in `assets/css/tokens.css`). Components are
  presentational: callers pass data and event attributes in.

  Stable hooks for tests: each component's root carries an `id` when given,
  and its inner parts carry `data-part` attributes.
  """
  use Phoenix.Component
  use DirmoonWeb, :verified_routes

  import DirmoonWeb.CoreComponents, only: [icon: 1]

  @crescent_path "M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"
  @underline_path "M4 14 C 120 4, 240 22, 360 12 S 540 6, 596 12"
  @rocket_flame_path "M-3.5 10 L0 21 L3.5 10 Z"
  @picker_shown_matches 10
  @rocket_body_path "M0 -17 C7 -10 8 1 6 10 L-6 10 C-8 1 -7 -10 0 -17 Z M-6 1 L-13 13 L-6 10 Z M6 1 L13 13 L6 10 Z"

  @doc """
  Renders the crescent moon mark, inline as SVG and decorative: the text next
  to it names the brand. Placeholder quality: the owner has not approved a logo.

      <.moon_mark />
      <.moon_mark tone="accent" size={14} />
  """
  attr :tone, :string, default: "ink", values: ~w(ink accent), doc: "ink on light, accent on dark"
  attr :size, :integer, default: 24, doc: "width and height in pixels"

  def moon_mark(assigns) do
    assigns = assign(assigns, :path, @crescent_path)

    ~H"""
    <svg
      data-moon-mark
      viewBox="0 0 24 24"
      width={@size}
      height={@size}
      aria-hidden="true"
      class="flex-none"
    >
      <path d={@path} class={moon_fill(@tone)} />
    </svg>
    """
  end

  @doc """
  Renders the rocket, nose up: ink body, lime flame. Decorative; the caller
  sizes and turns it with `class`.

      <.rocket class="size-10 rotate-180" />
  """
  attr :class, :any, default: nil

  def rocket(assigns) do
    assigns = assign(assigns, flame_path: @rocket_flame_path, body_path: @rocket_body_path)

    ~H"""
    <svg data-rocket viewBox="-14 -18 28 40" aria-hidden="true" class={["flex-none", @class]}>
      <path d={@flame_path} class="fill-accent" />
      <path d={@body_path} class="fill-ink" />
      <circle cx="0" cy="-4" r="2.8" class="fill-page" />
    </svg>
    """
  end

  @doc """
  Renders the brand: the moon mark and "dirmoon" (800 weight, 21px) as one
  link, as in the nav card and above the sign-in card.

      <.wordmark href="/" />
  """
  attr :href, :string, required: true, doc: "where the brand links to"

  def wordmark(assigns) do
    ~H"""
    <.link
      href={@href}
      data-part="brand"
      class="flex min-h-target-min items-center gap-[9px] text-[21px] font-extrabold tracking-[-0.03em] text-ink no-underline"
    >
      <.moon_mark />
      <span>dirmoon</span>
    </.link>
    """
  end

  @doc """
  Renders the landing page's floating nav card: the moon mark and "dirmoon"
  linking to the landing page on the left, the inner block (nav links) on the
  right. On a narrow screen the links are behind a menu button and open
  under the wordmark, with no script: the button is the label of a hidden
  checkbox.

      <.nav_card id="landing-nav">
        <.button variant="dark" href={~p"/users/log-in"}>Sign in</.button>
      </.nav_card>
  """
  attr :id, :string, required: true
  slot :inner_block, required: true

  def nav_card(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "mx-auto flex w-full max-w-content flex-wrap items-center justify-between gap-x-6 gap-y-2",
        "rounded-nav border border-line bg-page/80 py-2.5 pr-3 pl-[22px] shadow-nav backdrop-blur-md max-sm:pl-4",
        "has-[[data-part=menu-toggle]:checked]:bg-page"
      ]}
    >
      <.wordmark href={~p"/"} />
      <input
        type="checkbox"
        id={"#{@id}-toggle"}
        data-part="menu-toggle"
        aria-label="Menu"
        class="peer sr-only sm:hidden"
      />
      <label
        for={"#{@id}-toggle"}
        data-part="menu-button"
        class="flex size-11 cursor-pointer items-center justify-center rounded-control text-ink peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-ink sm:hidden"
      >
        <DirmoonWeb.CoreComponents.icon name="hero-bars-3" class="size-6" />
      </label>
      <nav
        aria-label="Main"
        class={[
          "text-sm font-medium",
          "max-sm:hidden max-sm:w-full max-sm:flex-col max-sm:items-stretch max-sm:gap-2.5 max-sm:pt-3.5 max-sm:pb-2.5 max-sm:peer-checked:flex",
          "sm:flex sm:flex-wrap sm:items-center sm:gap-x-7 sm:gap-y-2"
        ]}
      >
        {render_slot(@inner_block)}
      </nav>
    </div>
    """
  end

  @doc """
  Renders a link in the app shell's sidebar, on the app chrome. The `action` variant
  is outlined (the "New research" entry), the `link` variant is plain text.
  The active one is the current page: filled, marked `aria-current` and
  with a short lime bar at its left edge.

      <.app_sidebar_link href="/app/research/new" variant="action">New research</.app_sidebar_link>
      <.app_sidebar_link href="/app/runs" active>My researches</.app_sidebar_link>
  """
  attr :variant, :string, default: "link", values: ~w(action link)
  attr :active, :boolean, default: false, doc: "marks the current page"
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(href)
  slot :inner_block, required: true

  def app_sidebar_link(assigns) do
    ~H"""
    <.link
      aria-current={@active && "page"}
      data-variant={@variant}
      class={[
        "relative inline-flex min-h-target-min items-center gap-2.5 rounded-control px-3 text-sm no-underline",
        "transition-colors duration-150",
        sidebar_variant_class(@variant),
        if(@active,
          do: "bg-app-selected font-semibold text-on-app",
          else: "text-on-app-2 hover:bg-app-selected hover:text-on-app"
        ),
        @class
      ]}
      {@rest}
    >
      <span
        :if={@active}
        data-part="current-bar"
        aria-hidden="true"
        class="absolute top-2.5 bottom-2.5 left-1 w-[3px] rounded-pill bg-accent"
      ></span>
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc """
  Renders the eyebrow tag above a headline: mono, uppercase, on the chip fill.

      <.eyebrow>Google demand before you write a line of code</.eyebrow>
  """
  slot :inner_block, required: true

  def eyebrow(assigns) do
    ~H"""
    <span class="rounded-chip bg-chip px-3 py-[7px] font-mono text-xs uppercase tracking-[0.1em] text-ink">{render_slot(
      @inner_block
    )}</span>
    """
  end

  @doc """
  Renders a landing page headline: Inter 800, tight tracking, line height
  about 1. The `underline` slot holds the one phrase that carries the lime
  hand-drawn underline (`underlined/1`); it is rendered after the inner block. Past the
  underline's end a rocket flies off it (not on phones, where the headline
  fills the width).

      <.headline size="hero">
        Validate your business idea
        <:underline>before you build it.</:underline>
      </.headline>

      <.headline level="h2">Got an idea? <:underline>Check it first.</:underline></.headline>
  """
  attr :level, :string, default: "h1", values: ~w(h1 h2), doc: "the heading element"

  attr :size, :string,
    default: "page",
    values: ~w(hero page),
    doc: "hero is the landing hero (up to 84px), page is the other headlines (up to 64px)"

  slot :inner_block

  slot :underline, required: true, doc: "the phrase drawn over the lime underline"

  def headline(assigns) do
    assigns =
      assign(assigns,
        underline_path: @underline_path,
        rocket_flame_path: @rocket_flame_path,
        rocket_body_path: @rocket_body_path
      )

    ~H"""
    <.dynamic_tag
      tag_name={@level}
      class={["relative isolate m-0 font-extrabold text-balance", headline_size_class(@size)]}
    >
      {render_slot(@inner_block)}
      <.underlined>
        {render_slot(@underline)}
        <:trailing>
          <svg
            data-part="rocket"
            aria-hidden="true"
            viewBox="0 0 100 100"
            class="absolute bottom-[-0.14em] left-full size-[1em] overflow-visible max-sm:hidden"
          >
            <path
              d="M0 88 C 12 88, 23 83, 30 72"
              fill="none"
              stroke-width="6"
              stroke-linecap="round"
              stroke-dasharray="0.1 12"
              class="stroke-accent"
            />
            <g transform="translate(62 38) rotate(45) scale(1.8)">
              <path d={@rocket_flame_path} class="fill-accent" />
              <path d={@rocket_body_path} class="fill-ink" />
              <circle cx="0" cy="-4" r="2.8" class="fill-page" />
            </g>
          </svg>
        </:trailing>
      </.underlined>
    </.dynamic_tag>
    """
  end

  @doc """
  Renders a phrase over the lime hand-drawn underline the landing headlines
  carry, the stroke drawn behind the text. Lime means good news: underline
  only a phrase that says it. `trailing` is drawn after the stroke, placed
  against the phrase (the headline's rocket).

      <h1>Tak, <.underlined>ludzie tego szukają</.underlined>.</h1>
  """
  slot :inner_block, required: true
  slot :trailing, doc: "decoration placed against the underlined phrase"

  def underlined(assigns) do
    assigns = assign(assigns, underline_path: @underline_path)

    ~H"""
    <span data-part="underline" class="relative isolate inline-block">{render_slot(@inner_block)}<svg
      data-part="stroke"
      aria-hidden="true"
      viewBox="0 0 600 24"
      preserveAspectRatio="none"
      class="absolute bottom-[-0.14em] left-0 -z-10 h-[0.24em] w-full"
    ><path
        d={@underline_path}
        fill="none"
        stroke-width="7"
        stroke-linecap="round"
        vector-effect="non-scaling-stroke"
        class="stroke-accent"
      /></svg>{render_slot(
      @trailing
    )}</span>
    """
  end

  @doc """
  Renders the landing page's dark slate panel (the signed-in app uses the
  gray app tokens instead), used for the example report: a mono top bar with
  `dirmoon / <context>` on the left and a note on the right, then the inner
  block.

      <.dark_panel id="journey-report" context="ice skate rental" note="7 niches">
        ...
      </.dark_panel>
  """
  attr :id, :string, required: true
  attr :context, :string, required: true, doc: "shown as `dirmoon / <context>` in the top bar"
  attr :note, :string, required: true, doc: "short mono note at the right of the top bar"
  slot :inner_block, required: true

  def dark_panel(assigns) do
    ~H"""
    <section
      id={@id}
      data-surface="dark"
      class="w-full overflow-hidden rounded-panel bg-slate text-left text-on-slate shadow-panel"
    >
      <div
        data-part="top-bar"
        class="flex flex-wrap items-center justify-between gap-3 border-b border-slate-line px-5 py-3.5 font-mono"
      >
        <div class="flex items-center gap-2.5 text-xs text-on-slate-muted">
          <.moon_mark tone="accent" size={14} />
          <span data-part="context">dirmoon / {@context}</span>
        </div>
        <span data-part="note" class="text-[11px] text-on-slate-muted">{@note}</span>
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc """
  Renders a button, or a link styled as a button when given `href` or
  `navigate`. Always at least 44px tall.

  Variants: `dark` (ink fill, on light), `lime` (the one primary action in
  the app), `outline` (on the app's grays) and `ghost` (text only, on the
  app's grays).

      <.button variant="dark" href="/app/research/new">New research</.button>
      <.button variant="lime" size="large" phx-click="resume">Resume</.button>
      <.button variant="outline">Stop</.button>
  """
  attr :variant, :string, required: true, values: ~w(dark lime outline ghost)

  attr :size, :string,
    default: "default",
    values: ~w(default large),
    doc: "default is 44px at 14px text (nav), large is 48px at 15px text (panel actions)"

  attr :type, :string, default: "button", doc: "the button type; ignored for links"
  attr :class, :any, default: nil

  attr :rest, :global, include: ~w(href navigate name disabled form target rel)

  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    assigns =
      assign(assigns, :classes, [
        "inline-flex cursor-pointer items-center justify-center gap-2 rounded-control font-sans no-underline",
        "transition-[background-color,color,filter] duration-150 active:translate-y-px",
        "disabled:cursor-not-allowed disabled:opacity-60 phx-submit-loading:opacity-75",
        button_size_class(assigns.size),
        button_variant_class(assigns.variant),
        assigns.class
      ])

    if rest[:href] || rest[:navigate] do
      ~H"""
      <.link data-variant={@variant} class={@classes} {@rest}>{render_slot(@inner_block)}</.link>
      """
    else
      ~H"""
      <button type={@type} data-variant={@variant} class={@classes} {@rest}>
        {render_slot(@inner_block)}
      </button>
      """
    end
  end

  @doc """
  Renders a 36px outlined pill chip as a button, on the signed-in app's
  grays, as the example prompts are.

      <.chip phx-click="use_example" phx-value-number="1">Example</.chip>
  """
  attr :rest, :global
  slot :inner_block, required: true

  def chip(assigns) do
    ~H"""
    <button
      type="button"
      class={[
        "inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-pill font-sans text-[13px]",
        "transition-colors duration-150",
        "border border-app-line-strong bg-transparent px-3.5 text-on-app-2 hover:bg-app-selected hover:text-on-app"
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  @doc """
  Renders a type-to-search picker for one form field, in the app: a text
  field showing the chosen option's name and, under it, the options whose
  names, or other words given for them, hold what was typed (any case, accents ignored), at most
  #{@picker_shown_matches} at a time with the count of the others, or
  "No match". Opened with nothing typed (or with the chosen name), the list
  shows the chosen option highlighted among its neighbours, so Enter keeps
  it. Click or Enter chooses, Arrow Up and Down move through the matches,
  Escape or leaving the field closes the list and shows the chosen name
  again.

  The options are rendered once and filtered in the browser by the `.Picker`
  hook, so typing never reaches the server. The hidden input with the
  field's name is the source of truth for the chosen value: choosing sets it
  and fires an `input` event on it, so the form's `phx-change` runs as for
  any other field, and when the server changes it the hook shows the new
  option's name and marks it chosen. A value that matches no option shows as
  itself. An option's value may be empty. With errors, the root carries
  `data-invalid` and the id of the errors' element (`<id>-error`), from which
  the hook marks the text field invalid and described by them.

      <.picker
        id="research-country"
        field={@form[:country_code]}
        label="Country"
        icon="hero-globe-alt"
        options={[{"Poland", "PL"}, {"United States", "US"}]}
        label_class="text-xs text-on-app-muted"
        input_class="rounded-control"
      />
  """
  attr :id, :string, required: true, doc: "the id of the text field, which the label names"
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true, doc: "names the text field and its list"

  attr :label_class, :any,
    default: "sr-only",
    doc: "the label's look, shown above the field; read by screen readers only when not given"

  attr :icon, :string, required: true, doc: "the leading hero icon"

  attr :options, :list,
    required: true,
    doc: "`{name, value}` pairs, or `{name, value, also}` with other words the option is found by"

  attr :input_class, :any, default: nil, doc: "the text field's look"
  attr :class, :any, default: nil, doc: "the picker's place in its layout"

  def picker(%{field: field, options: options} = assigns) do
    options = Enum.map(options, &picker_option/1)

    assigns =
      assign(assigns,
        options: options,
        value: field.value,
        chosen_name: Enum.find_value(options, field.value, fn {name, value, _also} -> value == field.value && name end),
        errors: if(Phoenix.Component.used_input?(field), do: field.errors, else: []),
        shown_matches: @picker_shown_matches
      )

    ~H"""
    <div
      id={"#{@id}-picker"}
      phx-hook=".Picker"
      data-shown-matches={@shown_matches}
      data-invalid={@errors != []}
      data-error-id={"#{@id}-error"}
      class={["group/picker relative grid gap-1.5", @class]}
    >
      <label for={@id} class={@label_class}>{@label}</label>
      <input type="hidden" id={"#{@id}-value"} name={@field.name} value={@value} data-part="value" />
      <div data-part="field" class="flex flex-col gap-1.5">
        <div id={"#{@id}-control"} phx-update="ignore" class="relative">
          <.icon
            name={@icon}
            class="pointer-events-none absolute top-1/2 left-3 size-3.5 -translate-y-1/2 text-on-app-muted"
          />
          <input
            type="text"
            id={@id}
            value={@chosen_name}
            role="combobox"
            aria-expanded="false"
            aria-controls={"#{@id}-listbox"}
            aria-autocomplete="list"
            autocomplete="off"
            spellcheck="false"
            class={[
              "w-full cursor-pointer pr-8 pl-8 group-data-invalid/picker:border-warn",
              @input_class
            ]}
          />
          <.icon
            name="hero-chevron-up-down-mini"
            class="pointer-events-none absolute top-1/2 right-3 size-4 -translate-y-1/2 text-on-app-muted"
          />
          <div
            data-part="popup"
            hidden
            class="absolute top-full left-0 z-20 mt-1.5 w-full overflow-hidden rounded-tile border border-app-line-strong bg-app-raised shadow-nav"
          >
            <ul
              id={"#{@id}-listbox"}
              role="listbox"
              aria-label={@label}
              class="m-0 max-h-[min(320px,50vh)] list-none overflow-y-auto p-1"
            >
              <li
                :for={{{name, value, also}, index} <- Enum.with_index(@options)}
                id={"#{@id}-option-#{index}"}
                role="option"
                data-value={value}
                data-also={also}
                aria-selected={to_string(value == @value)}
                class="flex min-h-target-min cursor-pointer items-center rounded-control px-3 text-sm text-on-app data-highlighted:bg-app-selected aria-selected:font-semibold"
              >
                {name}
              </li>
            </ul>
            <p
              data-part="status"
              aria-live="polite"
              class="m-0 border-t border-app-line px-4 py-2.5 text-xs text-on-app-muted empty:hidden"
            >
            </p>
          </div>
        </div>
        <div :if={@errors != []} id={"#{@id}-error"} class="flex flex-col gap-1.5">
          <p :for={error <- @errors} class="m-0 flex items-center gap-2 text-sm text-on-app">
            <.icon name="hero-exclamation-circle" class="size-5 shrink-0 text-warn" />
            {DirmoonWeb.CoreComponents.translate_error(error)}
          </p>
        </div>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".Picker">
        export default {
          mounted() {
            this.text = this.el.querySelector("[role=combobox]")
            this.chosen = this.el.querySelector("[data-part=value]")
            this.popup = this.el.querySelector("[data-part=popup]")
            this.status = this.el.querySelector("[data-part=status]")
            this.shownMatches = Number(this.el.dataset.shownMatches)
            this.options = Array.from(this.el.querySelectorAll("[role=option]"), el => (
              {el, value: el.dataset.value, name: el.textContent.trim(), key: this.fold(el.textContent), also: this.fold(el.dataset.also || "")}
            ))
            this.matches = []
            this.highlighted = -1
            this.syncChosen()
            this.syncInvalid()
            this.text.addEventListener("input", event => { event.stopPropagation(); this.open(this.text.value) })
            this.text.addEventListener("change", event => event.stopPropagation())
            this.text.addEventListener("focus", () => this.text.select())
            this.text.addEventListener("click", () => this.popup.hidden && this.open(""))
            this.text.addEventListener("keydown", event => this.keydown(event))
            this.el.addEventListener("focusout", event => this.el.contains(event.relatedTarget) || this.close())
            this.popup.addEventListener("mousedown", event => event.preventDefault())
            this.popup.addEventListener("click", event => {
              const option = this.options.find(option => option.el === event.target.closest("[role=option]"))
              if (option) this.choose(option)
            })
          },
          updated() {
            this.syncChosen()
            this.syncInvalid()
          },
          chosenOption() {
            return this.options.find(option => option.value === this.chosen.value)
          },
          syncChosen() {
            const chosen = this.chosenOption()
            this.chosenName = chosen ? chosen.name : this.chosen.value
            this.options.forEach(option => option.el.setAttribute("aria-selected", String(option === chosen)))
            if (this.popup.hidden) this.text.value = this.chosenName
          },
          syncInvalid() {
            if (this.el.hasAttribute("data-invalid")) {
              this.text.setAttribute("aria-invalid", "true")
              this.text.setAttribute("aria-describedby", this.el.dataset.errorId)
            } else {
              this.text.removeAttribute("aria-invalid")
              this.text.removeAttribute("aria-describedby")
            }
          },
          fold(text) {
            return text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().trim()
          },
          keydown(event) {
            if (event.isComposing) return
            const open = !this.popup.hidden
            if (event.key === "ArrowDown" || event.key === "ArrowUp") {
              event.preventDefault()
              if (!open) return this.open("")
              if (this.matches.length === 0) return
              const step = event.key === "ArrowDown" ? 1 : -1
              this.highlight((this.highlighted + step + this.matches.length) % this.matches.length)
            } else if (event.key === "Enter" && open) {
              event.preventDefault()
              if (this.highlighted >= 0) this.choose(this.matches[this.highlighted])
            } else if (event.key === "Escape" && open) {
              event.preventDefault()
              this.close()
            }
          },
          open(query) {
            const key = this.fold(query)
            const found = this.options.filter(option => option.key.includes(key) || option.also.includes(key))
            const chosen = this.chosenOption()
            const aroundChosen = chosen && (key === "" || key === chosen.key)
            const start = aroundChosen ? this.windowStart(found.indexOf(chosen), found.length) : 0
            this.matches = found.slice(start, start + this.shownMatches)
            this.options.forEach(option => { option.el.hidden = !this.matches.includes(option) })
            const more = found.length - this.matches.length
            this.status.textContent =
              found.length === 0 ? "No match" : more > 0 ? `${more} more: keep typing to narrow the list` : ""
            this.popup.hidden = false
            this.text.setAttribute("aria-expanded", "true")
            const chosenIndex = this.matches.indexOf(chosen)
            this.highlight(chosenIndex >= 0 ? chosenIndex : this.matches.length > 0 ? 0 : -1)
          },
          windowStart(chosenIndex, foundCount) {
            const shownBefore = Math.floor((this.shownMatches - 1) / 2)
            return Math.max(0, Math.min(chosenIndex - shownBefore, foundCount - this.shownMatches))
          },
          highlight(index) {
            this.options.forEach(option => option.el.removeAttribute("data-highlighted"))
            this.highlighted = index
            const option = this.matches[index]
            if (!option) return this.text.removeAttribute("aria-activedescendant")
            option.el.setAttribute("data-highlighted", "")
            this.text.setAttribute("aria-activedescendant", option.el.id)
            option.el.scrollIntoView({block: "nearest"})
          },
          choose(option) {
            this.chosen.value = option.value
            this.syncChosen()
            this.close()
            this.chosen.dispatchEvent(new Event("input", {bubbles: true}))
          },
          close() {
            this.popup.hidden = true
            this.text.setAttribute("aria-expanded", "false")
            this.highlight(-1)
            this.text.value = this.chosenName
          }
        }
      </script>
    </div>
    """
  end

  @doc """
  Renders the prompt box, radius 22. On the light landing page it is white
  with a 1.5px ink border and the lime edge under it; in the signed-in app
  (`surface="app"`) it is a raised gray card with a 1px strong hairline and no
  edge, so the lime submit button stays the one accent. The inner block lays
  out its content.

      <.prompt_box class="flex flex-col">...</.prompt_box>
      <.prompt_box surface="app" class="flex flex-col">...</.prompt_box>
  """
  attr :surface, :string, default: "light", values: ~w(light app), doc: "the landing page or the signed-in app"
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def prompt_box(assigns) do
    ~H"""
    <div
      class={["rounded-prompt text-left", prompt_box_surface_class(@surface), @class]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc """
  Renders a Research Run's status label in the app, as in the runs list:
  failed with a warning icon, stopped muted, and running or awaiting a
  choice as an outlined pill. The caller passes the label.

      <.run_status id="run-1-status" status={:failed} label="Failed" />
  """
  attr :id, :string, required: true
  attr :status, :atom, required: true
  attr :label, :string, required: true

  def run_status(%{status: :failed} = assigns) do
    ~H"""
    <span id={@id} class="flex items-center gap-1.5 text-app-warn">
      <.icon name="hero-exclamation-triangle" class="size-[13px]" />{@label}
    </span>
    """
  end

  def run_status(%{status: :stopped} = assigns) do
    ~H"""
    <span id={@id} class="text-on-app-muted">{@label}</span>
    """
  end

  def run_status(assigns) do
    ~H"""
    <span
      id={@id}
      class="rounded-pill border border-app-line-strong px-[9px] py-[3px] text-on-app"
    >
      {@label}
    </span>
    """
  end

  defp picker_option({name, value}), do: {name, value, nil}
  defp picker_option({_name, _value, _also} = option), do: option

  defp moon_fill("ink"), do: "fill-ink"
  defp moon_fill("accent"), do: "fill-accent"

  defp headline_size_class("hero"), do: "max-w-[1000px] text-[clamp(50px,5.8vw,84px)] leading-[0.98] tracking-[-0.045em]"

  defp headline_size_class("page"), do: "max-w-[900px] text-[clamp(36px,4.6vw,64px)] leading-none tracking-[-0.04em]"

  defp button_size_class("default"), do: "min-h-target-min px-[18px] text-sm"
  defp button_size_class("large"), do: "min-h-12 px-[18px] text-[15px]"

  defp button_variant_class("dark"), do: "border-0 bg-ink font-semibold text-white hover:bg-slate"
  defp button_variant_class("lime"), do: "border-0 bg-accent font-semibold text-ink hover:brightness-105"

  defp button_variant_class("outline"),
    do: "border border-app-line-strong bg-transparent font-medium text-on-app hover:bg-app-selected"

  defp button_variant_class("ghost"), do: "border-0 bg-transparent font-medium text-on-app-muted hover:text-on-app"

  defp sidebar_variant_class("action"), do: "border border-app-line-strong font-semibold"
  defp sidebar_variant_class("link"), do: "border border-transparent font-medium"

  defp prompt_box_surface_class("light"), do: "border-[1.5px] border-ink bg-white shadow-prompt"
  defp prompt_box_surface_class("app"), do: "border border-app-line-strong bg-app-raised"
end
