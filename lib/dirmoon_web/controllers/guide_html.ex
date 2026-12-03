defmodule DirmoonWeb.GuideHTML do
  @moduledoc """
  The guides: public pages that teach how to validate a business idea, one
  template per guide under `guide_html/` plus the list of them (`index`),
  each inside the landing layout with the site's menu.

  Their text is fixed and written by hand. Every figure in them comes from
  the Sample Report (the owner's London coffee roastery research), and each
  links to the sample page it was read from; the price of one research comes
  from `Dirmoon.Billing.offer/0`.

  `guides/0` lists the guides in reading order and `guide/1` finds one by
  the last part of its address. A guide carries what the root layout puts in
  the page's head (`title`, `description`), the `heading` and `lead` its page
  opens with, and the `summary` shown where other pages link to it.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Billing
  alias DirmoonWeb.OfferDisplay
  alias DirmoonWeb.PageHTML
  alias DirmoonWeb.SampleReportController

  embed_templates "guide_html/*"

  @index_title "Guides: how to validate a business idea"
  @index_description "Plain guides to validating a business idea, testing it cheaply and finding a profitable niche, with figures from a real research."
  @share_image_alt "dirmoon: validate your business idea before you build it."
  @published "2026-12-03"

  @guides [
    %{
      slug: "how-to-validate-a-business-idea",
      template: :how_to_validate_a_business_idea,
      title: "How to validate a business idea before you build it",
      description:
        "Validate a business idea in five steps: check whether people search for it, what a customer is worth, who is on Google's first page and what competitors charge.",
      heading: "How to validate a",
      heading_underlined: "business idea",
      lead:
        "Validating a business idea means finding proof that people want it before you spend months and money building it. The cheapest proof is what people already type into Google, and you can read it in an afternoon.",
      summary: "Five steps that show whether people want your idea, using what they already type into Google."
    },
    %{
      slug: "how-to-test-a-business-idea",
      template: :how_to_test_a_business_idea,
      title: "How to test a business idea: 5 cheap tests before you build",
      description:
        "Five ways to test a business idea before you build it, cheapest first: search demand, talking to buyers, a one-page offer, a small ad test and selling it first.",
      heading: "How to test a",
      heading_underlined: "business idea",
      lead:
        "A test is anything that makes real people show, by what they do, whether they want what you plan to sell. Here are five, from the one that costs an hour to the one that puts money in your account.",
      summary: "Five tests, cheapest first, that make real people show whether they want what you plan to sell."
    },
    %{
      slug: "how-to-find-a-profitable-niche",
      template: :how_to_find_a_profitable_niche,
      title: "How to find a profitable niche with low competition",
      description:
        "Find a profitable niche with three checks: do people search for it, is a customer worth money, and how strong are the sites on Google's first page.",
      heading: "How to find a",
      heading_underlined: "profitable niche",
      lead:
        "A profitable niche is a specific thing people are already looking for, will pay for, and can't easily find a good answer to. That is three checks, and each one can be done with real numbers.",
      summary: "Three checks that separate a niche worth entering from one that only looks good."
    }
  ]

  @doc "Every guide, in reading order."
  def guides, do: @guides

  @doc "The guide whose address ends in `slug`, or nil."
  def guide(slug), do: Enum.find(@guides, &(&1.slug == slug))

  @doc "The title and description of the page that lists the guides."
  def index_title, do: @index_title
  def index_description, do: @index_description

  @doc "The share image's text, the same on every guide."
  def share_image_alt, do: @share_image_alt

  @doc """
  What the list of guides tells search engines it is, for the site at `site`
  (its own address, no trailing slash): a page of the site and its place in it.
  """
  def index_structured_data(site) do
    address = site <> "/guides"

    %{
      "@context" => "https://schema.org",
      "@graph" => [
        %{
          "@type" => "CollectionPage",
          "@id" => address,
          "url" => address,
          "name" => @index_title,
          "description" => @index_description,
          "inLanguage" => "en",
          "breadcrumb" => %{"@id" => address <> "#breadcrumb"}
        },
        breadcrumb(address, [{"Home", site <> "/"}, {"Guides", address}])
      ]
    }
  end

  @doc """
  What a guide tells search engines it is, for the site at `site`: an
  article published by dirmoon, and its place in the site.
  """
  def structured_data(guide, site) do
    address = site <> "/guides/" <> guide.slug
    organization = %{"@type" => "Organization", "@id" => site <> "/#organization", "name" => "dirmoon"}

    %{
      "@context" => "https://schema.org",
      "@graph" => [
        %{
          "@type" => "Article",
          "@id" => address <> "#article",
          "mainEntityOfPage" => address,
          "url" => address,
          "headline" => guide.title,
          "description" => guide.description,
          "datePublished" => @published,
          "inLanguage" => "en",
          "author" => organization,
          "publisher" => organization
        },
        breadcrumb(address, [{"Home", site <> "/"}, {"Guides", site <> "/guides"}, {guide.title, address}])
      ]
    }
  end

  defp breadcrumb(address, steps) do
    %{
      "@type" => "BreadcrumbList",
      "@id" => address <> "#breadcrumb",
      "itemListElement" =>
        for {{name, item}, position} <- Enum.with_index(steps, 1) do
          %{"@type" => "ListItem", "position" => position, "name" => name, "item" => item}
        end
    }
  end

  @doc """
  A guide's page: the site's menu, where the page is in the site, the
  heading and lead, the guide's parts (the inner block), then what to do
  next and the other guides.

      <.guide_page guide={@guide} other_guides={@other_guides}>
        <.part id="what-it-means" title="What validating means">
          <p>...</p>
        </.part>
      </.guide_page>
  """
  attr :guide, :map, required: true
  attr :other_guides, :list, required: true
  slot :inner_block, required: true

  def guide_page(assigns) do
    ~H"""
    <Layouts.landing>
      <:nav><PageHTML.site_nav current={:guides} /></:nav>

      <article id="guide" class="mx-auto flex w-full max-w-[720px] min-w-0 flex-col gap-10">
        <header class="flex flex-col gap-6">
          <.trail>
            <:step href={~p"/"}>Home</:step>
            <:step href={~p"/guides"}>Guides</:step>
          </.trail>
          <.headline>
            {@guide.heading}
            <:underline>{@guide.heading_underlined}</:underline>
          </.headline>
          <p
            id="guide-lead"
            class="m-0 text-[clamp(18px,1.6vw,21px)] leading-normal text-pretty text-body"
          >
            {@guide.lead}
          </p>
        </header>

        <div id="guide-parts" class="flex flex-col gap-12">
          {render_slot(@inner_block)}
        </div>

        <.next_step />

        <nav id="other-guides" aria-labelledby="other-guides-heading" class="flex flex-col gap-4">
          <h2
            id="other-guides-heading"
            class="m-0 text-[22px] leading-tight font-extrabold tracking-[-0.02em] text-ink"
          >
            More guides
          </h2>
          <.guide_links guides={@other_guides} place="guide" />
        </nav>
      </article>
    </Layouts.landing>
    """
  end

  @doc """
  One part of a guide: its heading, which other pages can link to by `id`,
  and its text. Paragraphs, lists and links inside it are styled here, so a
  guide's template holds only words.
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  def part(assigns) do
    ~H"""
    <section id={@id} data-part="guide-part" class="flex scroll-mt-28 flex-col gap-4">
      <h2 class="m-0 text-[clamp(24px,2.6vw,32px)] leading-[1.15] font-extrabold tracking-[-0.03em] text-balance text-ink">
        {@title}
      </h2>
      <div class={[
        "flex flex-col gap-4 text-[17px] leading-[1.65] text-body",
        "[&_p]:m-0 [&_strong]:font-semibold [&_strong]:text-ink",
        "[&_ul]:m-0 [&_ul]:flex [&_ul]:list-disc [&_ul]:flex-col [&_ul]:gap-2 [&_ul]:pl-5",
        "[&_ol]:m-0 [&_ol]:flex [&_ol]:list-decimal [&_ol]:flex-col [&_ol]:gap-2 [&_ol]:pl-5",
        "[&_li]:pl-1 [&_li]:marker:text-body-muted",
        "[&_a]:font-semibold [&_a]:text-ink [&_a]:underline [&_a]:decoration-accent [&_a]:decoration-2 [&_a]:underline-offset-4"
      ]}>
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  @doc """
  Figures from the Sample Report, set apart from the guide's own text, with a
  link to the sample page they were read from (`page` is that page's name in
  `DirmoonWeb.SampleReportHTML`).

      <.real_example page="coffee-roasteries-in-london">
        People in London search for coffee roasteries about 3,970 times a month.
      </.real_example>
  """
  attr :page, :string, default: "index"
  slot :inner_block, required: true

  def real_example(assigns) do
    ~H"""
    <aside
      data-part="real-example"
      class="flex flex-col gap-2 rounded-tile border border-line bg-white p-5 shadow-nav"
    >
      <span class="font-mono text-xs tracking-[0.1em] text-body-muted uppercase">
        From a real research
      </span>
      <p>{render_slot(@inner_block)}</p>
      <p class="text-[15px]">
        <.link
          href={SampleReportController.page_path(@page)}
          class={PageHTML.analytics_event(:sample_report, place: "guide")}
        >
          See it in the report
        </.link>
      </p>
    </aside>
    """
  end

  @doc """
  Where a page is in the site: a link for each step above it. The page
  itself is not repeated; its heading follows.
  """
  slot :step, required: true do
    attr :href, :string, required: true
  end

  def trail(assigns) do
    ~H"""
    <nav id="guide-trail" aria-label="Breadcrumb" class="text-[13px] text-body-muted">
      <ol class="m-0 flex list-none flex-wrap items-center gap-x-1.5 p-0">
        <li :for={step <- @step} class="flex items-center gap-x-1.5">
          <.link
            href={step.href}
            class="inline-flex min-h-target-min items-center text-body underline decoration-line-strong underline-offset-4 transition-colors duration-150 hover:text-ink hover:decoration-accent"
          >
            {render_slot(step)}
          </.link>
          <span aria-hidden="true">›</span>
        </li>
      </ol>
    </nav>
    """
  end

  @doc """
  Links to the given guides, each with its title and one line about it.
  `place` says where the links are, for the Guides event Plausible counts.
  """
  attr :guides, :list, required: true
  attr :place, :string, required: true

  def guide_links(assigns) do
    ~H"""
    <ul data-part="guide-links" class="m-0 flex list-none flex-col gap-3 p-0">
      <li :for={guide <- @guides}>
        <.link
          id={"guide-link-#{guide.slug}"}
          href={~p"/guides/#{guide.slug}"}
          class={[
            "group flex flex-col gap-1.5 rounded-tile border border-line bg-white p-5 no-underline",
            "transition-[border-color,box-shadow,translate] duration-150 hover:-translate-y-px hover:border-line-strong hover:shadow-nav",
            PageHTML.analytics_event(:guides, place: @place)
          ]}
        >
          <span class="text-[19px] leading-snug font-bold tracking-[-0.01em] text-ink underline decoration-transparent decoration-2 underline-offset-4 transition-colors duration-150 group-hover:decoration-accent">
            {guide.title}
          </span>
          <span class="text-[15px] leading-normal text-body">{guide.summary}</span>
        </.link>
      </li>
    </ul>
    """
  end

  # What a reader can do once they've read a guide: let dirmoon run the
  # search checks, or look at a finished report first. The price is the
  # configured one.
  defp next_step(assigns) do
    assigns = assign(assigns, :single_research, OfferDisplay.single_research(Billing.offer()))

    ~H"""
    <section
      id="guide-next-step"
      class="flex flex-col items-start gap-4 rounded-panel border border-line bg-white p-7 shadow-nav max-sm:p-5"
    >
      <h2 class="m-0 text-[clamp(24px,2.6vw,32px)] leading-[1.15] font-extrabold tracking-[-0.03em] text-balance text-ink">
        Let dirmoon run the search checks for you
      </h2>
      <p class="m-0 text-[17px] leading-[1.65] text-body">
        Describe your idea in one sentence. dirmoon finds what people type into Google, how often, what an ad click costs and who is on the first page, then tells you in plain words what to go for, what is harder and what to skip.
        <span id="guide-next-step-price">
          One research costs {@single_research.price}, {@single_research.price_note}.
        </span>
      </p>
      <div class="flex flex-wrap items-center gap-x-6 gap-y-3">
        <.button id="guide-start-link" variant="dark" size="large" href={~p"/"}>
          Validate your idea
        </.button>
        <.link
          id="guide-sample-report-link"
          href={SampleReportController.first_sample_path()}
          class={[
            "inline-flex min-h-target-min items-center text-[16px] font-semibold text-ink underline decoration-accent decoration-2 underline-offset-4",
            PageHTML.analytics_event(:sample_report, place: "guide")
          ]}
        >
          Read a real dirmoon report
        </.link>
      </div>
    </section>
    """
  end
end
