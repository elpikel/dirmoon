defmodule DirmoonWeb.Controllers.Page.HomeTest do
  use DirmoonWeb.ConnCase, async: true

  doctest DirmoonWeb.PageHTML, only: [analytics_event: 2, analytics_event_name: 1]

  @free_promise ~r/\b(free|trials?|no card|no credit card|without a card|credits?)\b/i

  test "a signed-out visitor sees the landing page on the dotted page with the nav card", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("[data-layout=landing].page-dots") |> Enum.count() == 1
    assert document |> LazyHTML.query("#landing-nav [data-part=brand]") |> Enum.count() == 1
  end

  test "the hero headline says to validate a business idea before building, with the lime underline",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    headline = LazyHTML.query(document, "#landing-hero h1")

    assert squish(headline) == "Validate your business idea before you build it."

    assert headline |> LazyHTML.query("[data-part=underline] svg[data-part=stroke] path.stroke-accent") |> Enum.count() ==
             1

    assert headline |> LazyHTML.query("[data-part=underline] svg[data-part=rocket]") |> Enum.count() == 1
  end

  test "the hero sign-up form has a labelled email input and a Create account button", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    form = LazyHTML.query(document, "#landing-hero form#sign-up-form-hero[action='/sign-up'][method=post]")
    [email_input_id] = form |> LazyHTML.query("input[type=email][name='user[email]']") |> LazyHTML.attribute("id")

    assert form |> LazyHTML.query("label.sr-only[for='#{email_input_id}']") |> squish() != ""
    assert form |> LazyHTML.query("button[type=submit]") |> squish() == "Create account"
  end

  test "the closing band has a second sign-up form", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    form = LazyHTML.query(document, "form#sign-up-form-closing[action='/sign-up']")
    [email_input_id] = form |> LazyHTML.query("input[type=email][name='user[email]']") |> LazyHTML.attribute("id")

    assert form |> LazyHTML.query("label.sr-only[for='#{email_input_id}']") |> squish() != ""
    assert form |> LazyHTML.query("button[type=submit]") |> squish() == "Create account"
    assert document |> LazyHTML.query("section#closing > p") |> Enum.count() == 0
  end

  test "the sign-up forms ask for the email only: no checkbox", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("form[id^=sign-up-form-] input[type=checkbox]") |> Enum.count() == 0
  end

  test "the page is in English, with an English title", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("html") |> LazyHTML.attribute("lang") == ["en"]

    assert document |> LazyHTML.query("title") |> squish() ==
             "Validate your business idea with Google search data · dirmoon"
  end

  test "the hero lead says what dirmoon does in two short sentences", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-hero #hero-lead") |> squish() ==
             "Describe your idea in one sentence. dirmoon checks what people really search for on Google and tells you, in plain words, if it's worth building."
  end

  test "the description offers testing an idea, within 160 characters",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert [description] = document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content")

    assert description ==
             "Niche finder: test a business idea with real monthly search volume and keyword competition."

    assert String.length(description) <= 160
  end

  test "the description keeps the search terms people use for this kind of tool", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert [description] = document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content")

    for phrase <- ["niche finder", "monthly search volume", "keyword competition"] do
      assert String.downcase(description) =~ phrase
    end
  end

  test "the landing page loads the analytics script from dirmoon's own domain and sends its events there", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    script = LazyHTML.query(document, "script#plausible-script[defer]")

    assert LazyHTML.attribute(script, "src") == ["/js/stats.js"]
    assert LazyHTML.attribute(script, "data-api") == ["/api/event"]
    assert LazyHTML.attribute(script, "data-domain") == [DirmoonWeb.Endpoint.host()]
  end

  test "signing up is counted as a named event that says which form was used", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    classes = fn selector ->
      document |> LazyHTML.query(selector) |> LazyHTML.attribute("class") |> hd() |> String.split()
    end

    for form <- ["hero", "closing"] do
      form_classes = classes.("form#sign-up-form-#{form}")
      assert "plausible-event-name=Sign+Up" in form_classes
      assert "plausible-event-form=#{form}" in form_classes
    end
  end

  test "signing in and going to pricing from the top bar are counted as named events with where they were clicked",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    classes = fn selector ->
      document |> LazyHTML.query(selector) |> LazyHTML.attribute("class") |> hd() |> String.split()
    end

    assert "plausible-event-name=Sign+In" in classes.("#sign-in-link")
    assert "plausible-event-place=nav" in classes.("#sign-in-link")
    assert "plausible-event-name=Pricing" in classes.("#pricing-link")
    assert "plausible-event-place=nav" in classes.("#pricing-link")
  end

  test "each landing section is marked once, under its own name, for the scroll event", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    sections = document |> LazyHTML.query("[data-track-section]") |> LazyHTML.attribute("data-track-section")

    assert sections == [
             "hero",
             "journey-launch",
             "journey-demand",
             "journey-click-price",
             "journey-competition",
             "journey-competitor-prices",
             "journey-arrival",
             "pricing",
             "closing"
           ]
  end

  test "the scroll event's name comes from the same place as the other event names", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("[data-scroll-event]") |> LazyHTML.attribute("data-scroll-event") ==
             [DirmoonWeb.PageHTML.analytics_event_name(:scroll)]
  end

  test "the app's pages carry no analytics events and no tracked sections", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})
    html = conn |> get(~p"/app/runs") |> html_response(200)

    refute html =~ "plausible-event"
    refute html =~ "data-track-section"
    refute html =~ "data-scroll-event"
  end

  test "the page names its one address and may be listed by search engines", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("link[rel=canonical]") |> LazyHTML.attribute("href") ==
             [DirmoonWeb.Endpoint.url() <> "/"]

    assert document |> LazyHTML.query("meta[name=robots]") |> Enum.count() == 0
  end

  test "a shared link shows the page's title, description and the sharing image", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    property = fn name -> document |> LazyHTML.query("meta[property='#{name}']") |> LazyHTML.attribute("content") end

    assert property.("og:type") == ["website"]
    assert property.("og:site_name") == ["dirmoon"]
    assert property.("og:url") == [DirmoonWeb.Endpoint.url() <> "/"]
    assert property.("og:title") == ["Validate your business idea with Google search data"]

    assert property.("og:description") ==
             document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content")

    assert property.("og:image:alt") == ["dirmoon: validate your business idea before you build it."]
    assert [image_url] = property.("og:image")
    assert String.starts_with?(image_url, DirmoonWeb.Endpoint.url() <> "/images/og")

    assert document |> LazyHTML.query("meta[name='twitter:card']") |> LazyHTML.attribute("content") ==
             ["summary_large_image"]
  end

  test "the sharing image the page names is served as a 1200 by 630 PNG", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    [image_url] = document |> LazyHTML.query("meta[property='og:image']") |> LazyHTML.attribute("content")

    image = get(conn, URI.parse(image_url).path)

    assert image.status == 200
    assert get_resp_header(image, "content-type") == ["image/png"]
    assert <<_signature::binary-size(16), 1200::32, 630::32, _rest::binary>> = image.resp_body
  end

  test "the structured data names the site and who runs it, and nothing the page doesn't say", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    home = DirmoonWeb.Endpoint.url() <> "/"

    assert [json] = document |> LazyHTML.query("script[type='application/ld+json']") |> Enum.map(&LazyHTML.text/1)
    assert %{"@context" => "https://schema.org", "@graph" => [website, organization]} = Jason.decode!(json)

    assert [description] = document |> LazyHTML.query("meta[name=description]") |> LazyHTML.attribute("content")

    assert website == %{
             "@type" => "WebSite",
             "@id" => home <> "#website",
             "url" => home,
             "name" => "dirmoon",
             "description" => description,
             "inLanguage" => "en",
             "publisher" => %{"@id" => home <> "#organization"}
           }

    assert %{"@type" => "Organization", "@id" => organization_id, "name" => "dirmoon", "url" => ^home, "logo" => logo} =
             organization

    assert organization_id == home <> "#organization"
    assert Map.keys(organization) == ["@id", "@type", "logo", "name", "url"]
    assert conn |> get(URI.parse(logo).path) |> response(200)
  end

  test "the hero holds only the headline, the lead and the sign-up form: no line about an existing website, no note under the form",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-hero p") |> LazyHTML.attribute("id") == ["hero-lead"]
    assert document |> LazyHTML.query("#landing-hero a[href='#existing-site']") |> Enum.count() == 0
    assert document |> LazyHTML.query("form[action='/sign-up'] p") |> Enum.count() == 0
  end

  test "the page has no section for an existing website: the journey, then pricing, then the closing band",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("main > section") |> LazyHTML.attribute("id") ==
             ~w(landing-hero journey pricing closing)
  end

  test "the pricing section has an eyebrow and no headline, then the two ways to pay", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    section = LazyHTML.query(document, "section#pricing")

    assert section |> LazyHTML.query("#pricing-heading") |> squish() == "Pricing"
    assert section |> LazyHTML.query("h2") |> Enum.count() == 0

    assert section |> LazyHTML.query("#pricing-options > article") |> LazyHTML.attribute("id") ==
             ~w(pricing-single-research pricing-bundle)
  end

  test "each way to pay is its price paid once, its validations and how long they stay valid",
       %{conn: conn} do
    offer = Dirmoon.Billing.offer()
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing-single-research") |> squish() ==
             "$#{offer.single_price} paid once One validation Valid for #{offer.single_valid_months} months"

    assert document |> LazyHTML.query("#pricing-bundle") |> squish() ==
             "$#{offer.bundle_price} paid once #{offer.bundle_researches} validations Valid for #{offer.bundle_valid_months} months"

    assert document |> LazyHTML.query("#pricing [data-part=details]") |> Enum.count() == 0
  end

  test "the pricing section offers no monthly plan", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    pricing = document |> LazyHTML.query("#pricing") |> squish()

    refute pricing =~ "a month"
    refute pricing =~ ~r/monthly plan/i
  end

  test "the pricing section has no line listing what a research includes", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing-includes") |> Enum.count() == 0
    refute document |> LazyHTML.query("#pricing") |> squish() =~ "Each research includes"
    assert document |> LazyHTML.query("#pricing-options ul, #pricing-options li") |> Enum.count() == 0
  end

  test "the prices are plain text on the page: no cards, no buttons, and the closing form stays the one place to sign up",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing a, #pricing button") |> Enum.count() == 0
    assert document |> LazyHTML.query("#pricing-options > article.bg-white") |> Enum.count() == 0
    assert document |> LazyHTML.query("main [data-variant=lime]") |> Enum.count() == 0
    assert document |> LazyHTML.query("section#closing form#sign-up-form-closing") |> Enum.count() == 1
  end

  test "nothing in the pricing section says how to pay", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#pricing p[id$=how-to-pay]") |> Enum.count() == 0
  end

  test "the nav offers the sample report and the guides, then a Pricing link to the pricing section next to Sign in", %{
    conn: conn
  } do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-nav nav a") |> LazyHTML.attribute("id") ==
             ~w(how-it-works-link sample-report-link guides-link pricing-link sign-in-link)

    assert document |> LazyHTML.query("#landing-nav a#pricing-link[href='#pricing']") |> squish() == "Pricing"
    assert document |> LazyHTML.query("#landing-nav a#pricing-link[data-variant]") |> Enum.count() == 0
  end

  test "the nav and the journey link to the sample report, each counted as Sample Report with its place",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    links =
      for id <- ~w(sample-report-link journey-sample-report-link) do
        link = LazyHTML.query(document, "##{id}")
        [classes] = LazyHTML.attribute(link, "class")

        {LazyHTML.attribute(link, "href"),
         classes |> String.split() |> Enum.filter(&String.starts_with?(&1, "plausible-"))}
      end

    assert links == [
             {["/business-validation-report/coffee-roastery-london"],
              ["plausible-event-name=Sample+Report", "plausible-event-place=nav"]},
             {["/business-validation-report/coffee-roastery-london"],
              ["plausible-event-name=Sample+Report", "plausible-event-place=journey"]}
           ]
  end

  test "nothing on the landing page promises anything free, a trial or no card", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    meta_texts =
      document
      |> LazyHTML.query("title, meta[name=description], meta[property^='og:'], meta[name^='twitter:']")
      |> Enum.flat_map(&[LazyHTML.text(&1) | LazyHTML.attribute(&1, "content")])

    page_text = Enum.join([squish(LazyHTML.query(document, "body")) | meta_texts], " ")

    assert "Try it free" =~ @free_promise
    refute "A freelancer's freedom" =~ @free_promise
    refute page_text =~ @free_promise
  end

  test "the page nowhere names the keyword API's vendor",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    refute document |> LazyHTML.query("main") |> squish() =~ "DataForSEO"
  end

  test "the journey has no paragraph of search terms under its steps", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#journey-lead") |> Enum.count() == 0
    refute document |> LazyHTML.query("main") |> squish() =~ "niche finder"
  end

  test "the journey asks whether to start the business", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    journey = LazyHTML.query(document, "#journey")

    assert journey |> LazyHTML.query("h2.sr-only") |> squish() == "Should I start this business?"
    refute squish(journey) =~ "From idea to decision"
    assert journey |> LazyHTML.query("#journey-intro") |> Enum.count() == 0
    assert document |> LazyHTML.query("#how-it-works") |> Enum.count() == 0
  end

  test "the journey is one trip of six numbered stops, from the launch to the arrival", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    journey = LazyHTML.query(document, "#journey #journey-steps")

    assert journey |> LazyHTML.query("[data-part=step]") |> LazyHTML.attribute("id") ==
             ~w(journey-steps-launch journey-steps-demand journey-steps-click-price journey-steps-competition journey-steps-competitor-prices journey-steps-arrival)

    assert journey |> LazyHTML.query("[data-part=step] [data-part=number]") |> Enum.map(&squish/1) ==
             ~w(01 02 03 04 05 06)

    assert journey |> LazyHTML.query("[data-part=step] h3") |> Enum.map(&squish/1) == [
             "How do I validate my business idea?",
             "How do I know if people are searching for my business idea?",
             "What would a Google Ads click cost for my idea?",
             "Who shows up first on Google, and is the competition too strong?",
             "What do my competitors charge?",
             "What are my chances of a successful business?"
           ]

    assert journey |> LazyHTML.query("[data-part=label]") |> Enum.count() == 0
  end

  test "a dotted path passes a plain numbered marker at every stop, with no rocket, pad or flag",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    journey = LazyHTML.query(document, "#journey-steps")

    assert journey |> LazyHTML.query("[data-part=flight-path][aria-hidden=true]") |> Enum.count() == 1
    assert journey |> LazyHTML.query("svg[data-rocket]") |> Enum.count() == 0

    assert journey |> LazyHTML.query("[data-part=step] [data-part=marker]") |> LazyHTML.attribute("data-marker") ==
             ~w(launch question question question question arrival)

    assert journey |> LazyHTML.query("[data-part=marker] .hero-flag-solid") |> Enum.count() == 0
  end

  test "each of the traveller's questions is answered at its stop, with no example business", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    answers =
      Enum.map(
        ~w(demand click-price competition competitor-prices),
        &(document |> LazyHTML.query("#journey-steps-#{&1} [data-part=lead]") |> squish())
      )

    assert answers == [
             "dirmoon shows how many times a month people search for your business idea on Google.",
             "dirmoon shows what businesses pay Google for one ad click. A high price means a customer is worth money.",
             "dirmoon lists every site on Google's first page, the first 10 results it shows, and tells you how hard it is to get there.",
             "Ask, and dirmoon opens your competitors' pages and lists the prices they publish, each with a link."
           ]

    assert document |> LazyHTML.query("#journey [data-part=lead] strong") |> Enum.count() == 0
    refute document |> LazyHTML.query("#journey") |> squish() =~ ~r/skate/i
  end

  test "each question appears exactly once on the page", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    main = document |> LazyHTML.query("main") |> squish()

    for question <- [
          "How do I know if people are searching for my business idea?",
          "What would a Google Ads click cost for my idea?",
          "Who shows up first on Google, and is the competition too strong?",
          "What do my competitors charge?"
        ] do
      assert main |> String.split(question) |> Enum.count() == 2
    end

    assert document |> LazyHTML.query("#journey dl, #journey [data-part=questions]") |> Enum.count() == 0
  end

  test "the journey no longer has a step about dirmoon checking real search data", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    journey = document |> LazyHTML.query("#journey") |> squish()

    refute journey =~ "dirmoon checks real search data"
    refute journey =~ "It does not guess"
    refute journey =~ "AI only suggests where to look"
    refute journey =~ "API fees"
    assert document |> LazyHTML.query("#journey-steps-research, #journey-steps-sources") |> Enum.count() == 0
  end

  test "the trip launches from the idea described in one sentence", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    launch = LazyHTML.query(document, "#journey-steps-launch")

    assert launch |> LazyHTML.query("[data-part=lead]") |> squish() ==
             "Describe your business idea in one sentence. dirmoon checks it against what people really search for on Google."

    assert launch |> LazyHTML.query("blockquote") |> Enum.count() == 0
  end

  test "the last step answers in plain words and says which topics to go for, without an example or a report mock-up",
       %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    arrival = LazyHTML.query(document, "#journey-steps-arrival")

    assert arrival |> LazyHTML.query("[data-part=lead]") |> squish() ==
             "dirmoon gives you a plain answer: people search for this, they search but not many, or almost nobody does. " <>
               "It tells you what to go for, what is harder and what to skip."

    assert arrival |> LazyHTML.query("[data-part=decision]") |> Enum.count() == 0

    assert document |> LazyHTML.query("#journey [data-surface=dark], #journey figure") |> Enum.count() == 0
  end

  test "a signed-out visitor is offered sign-in in the nav", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#landing-nav a#sign-in-link[data-variant=dark][href='/users/log-in']") |> squish() ==
             "Sign in"

    assert document |> LazyHTML.query("#landing-nav a[href='/app']") |> Enum.count() == 0
  end

  test "a signed-in user opening the landing page is redirected to the app", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    conn = get(conn, ~p"/")

    assert redirected_to(conn) == ~p"/app"
  end

  test "after logging out the landing page shows no notice", %{conn: conn} do
    %{conn: conn} = sign_up_and_log_in_user(%{conn: conn})

    conn = delete(conn, ~p"/users/log-out")

    document = conn |> recycle() |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#flash-group, [role=alert]") |> Enum.count() == 0
  end

  test "the landing page never says brief or page plan, nor promises content written for you", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    text = squish(document)

    refute text =~ ~r/\bbriefs?\b/i
    refute text =~ ~r/page plans?/i
    refute text =~ ~r/writes content|hand to whoever/i
  end

  defp squish(node) do
    node |> LazyHTML.text() |> String.split() |> Enum.join(" ")
  end

  test "the landing page carries the Google Search Console verification tag", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("meta[name=google-site-verification]") |> LazyHTML.attribute("content") ==
             ["x6qNOsfExRinEGMRXsyjsJK4PZuDyxY9mKsv-riOA_c"]
  end

  test "the landing page carries the Bing Webmaster Tools verification tag", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query(~s(meta[name="msvalidate.01"])) |> LazyHTML.attribute("content") ==
             ["BE0CFAD70F8C7A2712273F550B6B7166"]
  end
end
