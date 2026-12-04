# dirmoon

dirmoon turns a plain-language business description into a ranked list of search niches worth going after: whether people search for the idea, which niches to go for, which are harder and which to skip, and who is on Google's first page. It validates the business idea and nothing more: it writes no Brief any more (the code stays, unreachable from the app) and builds, hosts or publishes no page. It exists to answer "does anyone search for this?" before anything is built.

## Language

The terms below are internal (code, schemas, docs); readers never see them. Screens, emails and the landing page say instead: Niche → "thing people look for" (the tab "What people look for"; each keeps its own name; never "topic", "need", "theme" or "group" on a screen), Phrase → "search" or "what people type into Google" (the tab "What they type"), Rejected Phrases → "Searches I left out", Seed → "starting ideas" / "starting searches", Volume → "how many times a month people type it" ("typed N times a month"), CPC → "what businesses pay Google for one ad click" ("ad click price"), SERP / top 10 → "Google's first page", said on each screen where it first appears as "the first 10 results Google shows" (on the progress screen always in that form), Competition Verdict → what it means for a page ("A good page can get onto it.", "Getting onto it is possible, but not at once.", "Getting onto it will be hard and slow."), Demand → "typed N times a month", Recommendation → the groups "Go for these", "Harder to get onto Google's first page" and "Skip: almost nobody searches" ("Don't spend time on these" on the answer view) and the labels "Best chance" (Start Here, left off its card on the answer view, whose heading says it) or "Good chance" (Go), "Possible, but not at once", "Hard to get in" or "First page not checked" (Harder) and "Don't spend time on this" (Skip), Answer → "The answer", Start Here → "Your best chance" ("Your best chance, though not an easy one" when it is Harder; the ones after it are "Other things people look for, worth going after"), Awaiting Choice → "Done"; Brief and Page appear on no screen, email or the landing page (the former screen word "page plan" is gone with them); only the landing hero, title and meta description keep "niche finder", "monthly search volume" and "keyword competition" for search engines, explained in passing.

### Tenancy

**Sample Report**:
A finished report of one real research (the owner's London coffee roastery idea, 2026-12-01), published at `/business-validation-report/coffee-roastery-london` for visitors to see what they would get. Its pages are ordinary templates with fixed text and figures in the site's shared layout; they read nothing from the database and share no code with the results screen. On screen the menu calls it "Sample validation report" and the breadcrumb "Business validation report".
_Avoid_: demo report, example run

**Guide**:
A public page with fixed, hand-written text that teaches one thing about validating a business idea, at `/guides/<name>`; `/guides` lists them. A Guide quotes figures only from the **Sample Report** and links each to the sample page it was read from. On screen the menu calls them "Guides".
_Avoid_: article, blog post

**Account**:
The business that uses dirmoon and owns its data: every Research Run, Niche and Page belongs to one Account, and a Site Scan belongs to it through its run.
_Avoid_: Customer (as a model name), tenant, organization, workspace

**User**:
A person who signs in to dirmoon with a magic link sent to their email; there are no passwords.

**Membership**:
The link between a User and an Account; a User acts in the Account of their first Membership. No roles yet.

**Sign-up**:
Creating an account from the landing page: an email creates a User, their Account and the Membership, and sends a sign-in link.
_Avoid_: Registration, waitlist

### Research

**Research Run**:
One pass of the pipeline for one business description, in one Mode, for one Market and optionally one city. The city is checked against the keyword API's cities of the country when the run is started: a name several cities share is asked about, and the run keeps the chosen city's name ("Portland, Oregon") and location code. Stored in `research_runs`, with the Market's country and language names copied onto the run when it starts; a run with no country (the whole world) stores instead the country its Google first pages are read from.
_Avoid_: Job, search, analysis, project

**Market**:
The country and language a Research Run targets, chosen separately on the new research screen: a country from the Google Ads locations of type Country (its ISO code, the keyword API's location code and its name) and a language the keyword API accepts. Both lists come from DataForSEO, are stored in `market_countries` and `market_languages`, and are fetched again once older than a configured number of days. The country is optional: no country means the whole world ("Whole world" on screen), whose searches are counted worldwide; such a run has no city, can't be an Existing Site, and, since Google has no worldwide first page, reads its first pages as seen from one configured country (`first_page_country_for_world`), which is stored on the run when it starts. A first run starts in the United States, in English; later runs start in the Market of the Account's latest run, the whole world included.
_Avoid_: Locale, region

**Mode**:
Which kind of business a Research Run is for: **New Idea** (nothing exists yet) or **Existing Site** (a site with a domain, which also gets a Site Scan). A research started from the new research form is always a New Idea; Existing Site runs can no longer be started from the app, and the ones already stored still open.

**Step**:
One of the eight parts of a Research Run (Seeds, Expansion, Volumes, Filter and Group, Competition, Current Positions, Recommendations, Brief), each with its own status and stored output; while it runs, its progress (how many items of how many, or the size of its one long call) is stored on it and shown under it. Steps 1–7 follow each other on their own and are the seven the run screen shows. Step 8 exists in code only: it started when the owner chose a Niche, which the app no longer offers, and a stored Step 8 is never shown.
_Avoid_: Stage, phase, task

**Step Group**:
One of the four groups the eight Steps fall into: Phrases (Steps 1–2), Demand (3–4), Competition (5–7), Brief (8, never shown).
_Avoid_: Stage

**Awaiting Choice**:
The state of a Research Run whose Steps 1–7 are done. The name is from when the owner then chose a Niche for a Brief; the app no longer offers that choice, so every screen shows this state as finished ("Done", "The research is done.").

### Phrases

**Phrase**:
Something people really type into Google, as DataForSEO returns it. Stored in `keywords`, once for all Accounts.
_Avoid_: Keyword (outside table and API names), query, term

**Seed**:
A search phrase guessed by the LLM from the business description, used only as input to Expansion. It becomes a Phrase only if the keyword API returns it.

**Expansion**:
Turning Seeds into the few hundred Phrases people really type, through the keyword API.

**Volume**:
Monthly searches for a Phrase in a location: the country, and the city when given, or the whole world for a run with no country. Shared across Accounts and reused for 30 days.

**CPC**:
What advertisers pay per click on a Phrase; the sign that the traffic is worth money. Shown in USD, as the keyword API returns it.

**Trend**:
A Phrase's Volume over the last 12 months. A Niche's trend sums its kept Phrases' Trends month by month (near-identical Phrases once), keeping only the months all of them cover, at most twelve.

**Metrics**:
A Phrase's Volume, CPC and Trend in one location, as last fetched: one row per Phrase and location (`keyword_metrics`), shared across Accounts and reused for 30 days. Worldwide Metrics are one more location, kept under a reserved location code no real place has.

**Rejected Phrase**:
A Phrase dropped from a Research Run, kept with its reason: by the Volumes step, when Google can't count searches for its text (a symbol such as ™, more than 80 characters or 10 words, or the keyword API refusing it: "Google can't count searches with a symbol like ™"); by the filter step, as outside the business, left out of every Niche, beyond the limit of Phrases analysed, another spelling of a kept Phrase, or one of Google's close variants of a kept Phrase (the same figures and the same words once order, endings, repeats and short joining words don't count: "Google counts this as the same search as “coffee roastery”"); or by the competition check, when Google's first page couldn't be read for it ("I couldn't read the first 10 results Google shows for this search"). A Niche left with no kept Phrase is no longer listed. "Searches I left out" shows only the Rejected Phrases that were read and left out, grouped by reason: one beyond the limit of Phrases analysed was never read, and another spelling or a close variant of a kept Phrase is not left out (its search is there under the kept form); both stay stored but are neither counted nor listed.

### Competition

**SERP Snapshot**:
Google's top 10 results for a Phrase in a location on a given date: position, address and title of each. Shared across Accounts and reused for 30 days.

**Page Type**:
The label a Research Run gives a top-10 result: direct competitor, directory, forum, portal or blog. Blogs, forums and directories are the weak types; many of them on the first page make a Niche attractive. A result from a big site (a configured list: national directories and review sites, marketplaces, social networks, the largest forums) is always a portal, which is hard to get ahead of.

**SERP Assessment**:
One Research Run's judgement of a SERP Snapshot: the Page Type of each result and the Competition Verdict. It depends on the business, so it is never shared. A Phrase picked for the check whose first page the keyword API couldn't fetch gets none: it becomes a Rejected Phrase.

**Competition Verdict**:
How hard a top 10 is to break into: **weak** (weak Page Types hold more than half), **strong** (direct competitors hold more than half, or five or more places) or **medium**.

**Current Position**:
Where an Existing Site already ranks for a Phrase, with the address that ranks. From the keyword API's ranked phrases for the domain in the run's country, and, for the Phrases those don't place, the run's own SERP Snapshots. When the keyword API can't give ranked phrases, only the SERP Snapshots are used and Step 6 says so. A result counts as the site when its host is the run's domain or `www.` and the domain. Kept per run, for kept and rejected Phrases.

**Quick Win**:
A Phrase whose Current Position is between 8 and 20: the cheapest to push up.

**Price Check**:
What a Niche's direct competitors charge, looked up on demand: the owner starts it for one Niche on the results screen and dirmoon reads up to five Competitor Pages for the Competitor Offers they state. It is not a Step: the run keeps its eight Steps, and the LLM requests it sends add to the run's API Cost.
_Avoid_: Pricing (as a model name)

**Competitor Page**:
One direct competitor's address a Price Check reads: the best-placed address of one domain labelled direct competitor on Google's first page for the Niche's Phrases. It is not a Page (the record of a Brief): dirmoon keeps only what it states. A Price Check notes for each one: prices found, no prices found, or the page could not be opened.

**Competitor Offer**:
One price a Competitor Page states: what it is for, the price exactly as written on the page and a quote from the page that contains it. An offer whose quote is not in the page text, or whose price is not in its quote, is dropped, so no price is ever invented.

### Site Scan

**Site Scan**:
Reading an Existing Site's own pages and checking them, one per Research Run, started with the run. It reads up to the page limit (50) of the site's own pages within its robots.txt, checks the links it found, asks outside services what they say about the site (phone speed, Google's rough count of its indexed pages, its Google Business Profile, its Linking Sites), and, once Step 4 has made the Niches, matches its pages to them. It is not a Step: it runs beside Steps 1–7 with its own status (scanning, done, failed), so a site that can't be read never fails the research; a failed scan, or one that stopped storing anything, can be run again and keeps the pages already read. It stores facts, never conclusions; Findings are worked out from them when shown.
_Avoid_: Audit

**Scanned Page**:
One page of the site a Site Scan read, in read order: its address, the HTTP status it answered with, its Page Facts and the Niche it was matched to, if any. A page whose read ended on another host has no Page Facts; a page that gave no answer keeps only why. Stored in `scanned_pages`, at most the page limit per scan. It is not a Page (the record of a Brief) and not a Competitor Page.

**Page Facts**:
What dirmoon reads off one web page without judging it: title, description, canonical address, robots meta, headings, amount of text, images with and without descriptions, links, declared language, phone set-up (viewport), structured data and the business name it gives, phone and e-mail links, and ways to act. Kept in full for a Scanned Page; a Competitor Page keeps only the few that compare one page with another. The HTML itself is never kept.

**Finding**:
One thing a Site Scan tells the owner, worked out from the stored facts, the run's Niches and its Current Positions: which of five questions it answers (can Google find the site, what each page says, does the site cover what people search for, does it work for a visitor, does it show a real business), the check, its level (problem, warning, not checked, good), the pages concerned and the figures behind it. A Finding says only what was measured; a check that could not be made is "not checked" with its reason (the service isn't connected, Demo Data, the request failed or was refused, the speed test's quota or it couldn't open the page, no business name on the site, no data for the site, the page limit was reached, the matching hasn't run yet). Never stored and never written by the LLM.
_Avoid_: Issue

**Linking Sites**:
How many other sites link to a site, as DataForSEO's own link index knows: an approximate count, never the whole web. Asked for the Existing Site's domain by its Site Scan and for each Competitor Page's domain by a Price Check, so the owner can compare them; no data is unknown, never zero.

### Niches

**Niche**:
A set of Phrases that share an intent, offered to the owner with its Recommendation as one thing to go after. Stored in `clusters`.
_Avoid_: Cluster (outside the table name), topic, group, segment

**Worth Going After**:
A Niche still on offer (proposed or chosen, not rejected) whose Recommendation is Go or Harder.

**Demand**:
How many times a month people type a Niche's kept Phrases in the place the run is judged on, a missing Volume counting as none. The place is decided once per run: the city when the run names one and at least one of its kept Phrases is searched there (a city Volume above 0), otherwise the country, and the Answer then says Google has no figures for the city; on a city run a Niche with no city Volume then has a Demand of 0. A run with no country is judged on the whole world, on its worldwide Volumes. Phrases with the same Volume, CPC and Trend are counted once, because the keyword API reports one figure for near-identical searches; since Step 4 leaves Google's close variants of one search out, such a pair is now rare, and the rule stays for unrelated searches that happen to share figures.
_Avoid_: Popularity

**Recommendation**:
What dirmoon says to do about a Niche, worked out when shown from its Demand and its pooled Competition Verdict, never stored and never written by the LLM: **Go** (Demand at or above the skip cut-off and a weak verdict), **Harder** (the same Demand with a medium or strong verdict, or a first page none of whose Phrases was checked) or **Skip** (Demand below the cut-off, whatever the competition). The cut-off is configured, with a lower one for a run judged on its city; a run judged on the whole world uses the country cut-off (there is no worldwide one). Niches are ranked Go, Harder, Skip, and within each by Demand times the share of first-page results a business's page can beat (checked ones first, then the model's order).
_Avoid_: Grade

**Answer**:
What the results say about the whole business idea, worked out when shown from the summed Demand of the Niches still on offer: almost nobody searches for it (below the skip cut-off), people search for it but not many (below the configured "many" cut-off, lower for a city, the country's for the whole world), people search for it, or there is no Niche left to choose. Built from counts, never by the LLM.

**Start Here**:
The one Niche the results tell the owner to begin with: the first Go Niche still on offer in rank order, or the first Harder one when there is none; with neither there is none.

**Reading**:
The LLM's two-sentence comment on a Niche, written in Step 4: what the people searching it want. Only a Niche has a Reading; a run's view of a top 10 is a SERP Assessment.

**Proposed Niche**:
A Niche Step 4 proposed that the owner has neither chosen nor rejected; every Niche starts proposed.

**Chosen Niche**:
A Niche the owner picked to get a Brief. A Research Run can have several, chosen one at a time. A Niche can no longer be chosen from the app; Chosen Niches already stored stay chosen.

**Rejected Niche**:
A Niche the owner dropped from the results. It can no longer be done from the app; stored ones stay hidden.

### Output

**Brief**:
The plan and the text of one page about the Chosen Niche, written by Step 8 in the market language: title, H1, URL slug, intro, sections as customer questions with their answers, the Short Answer, the Phrases to cover, and the business details the owner fills in. dirmoon builds no page from it. A Brief can no longer be started from the app, and stored ones are not shown (the code stays, unreachable).

**Short Answer**:
The one-sentence direct answer to a Brief's first question, for the top of the page.

**Page**:
The record that holds one Chosen Niche's Brief, with its status while Step 8 writes it (writing, ready, failed). Stored in `pages`, one per Chosen Niche. Stored Pages stay in the database but no screen shows or links them. It is not a web page: dirmoon builds, hosts and publishes none.
_Avoid_: Produced page, Landing page (for the record), article, post

**Demo Data**:
Obviously synthetic output from a demo adapter (the LLM and the keyword API only), used in dev while that service has no credentials; the app shows "TEST DATA" with the names of the services answered this way. Demo Data never says anything about the owner's real site or business: the ranked phrases, indexed page count, Business Profile, Linking Sites, the matching of pages to Niches and the drafted description have no demo answer and show as not done.

**Placeholder**:
Bracketed upper-case English text (`[PRICE]`, `[PHONE]`, `[BUSINESS NAME]`) marking a value the business owner must supply; the generator never fills it in, and a price, phone, e-mail or address the LLM writes is replaced by one.

**API Cost**:
What a Research Run has itself spent on paid API requests, in USD, recorded for every run and never shown on a screen, to any Account; the owner looks it up from the console. Shared market data it reused and requests it had already paid for add nothing.

### Paying

Screens say "research" for a Research Run and "researches left" for what the Allowances still hold; "Allowance" and "Unpaid Access" never appear on a screen.

**Single Research**:
One research bought with a one-off payment at the configured price, to try dirmoon. It is valid for the configured months from the day it is paid, like a Bundle's researches, and is lost if not used by then. It can be bought again at any time, by an Account that holds a Bundle too.

**Bundle**:
The configured number of researches bought with one payment at the configured price, valid for the configured number of months from the day it is paid (ADR-0005). It does not renew. An Account can buy another at any time; each Bundle keeps its own end date, and researches left when it ends are lost.
_Avoid_: Tier, package

**Allowance**:
A number of researches an Account has paid for, one row per payment Stripe confirmed: a Bundle's researches, valid until the Bundle ends, or 1 for a Single Research, valid for its own configured months. Every Allowance ends. Starting a Research Run spends one research from the Allowance that ends soonest, and the run keeps which. An Account with nothing left keeps its results and can start nothing new.
_Avoid_: Credit, balance

**Research Cap**:
How many Briefs and how many Price Checks one Research Run includes (configured). Applies to every run, an Unpaid Access Account's too. A failed Brief doesn't count; a failed Price Check does, but running it again is always allowed. Only the Price Check cap is shown (on the Billing screen) or reachable; the Brief cap (`briefs_per_research`) stays in config and code but is shown nowhere, since a Brief can no longer be started.

**Unpaid Access**:
A mark on an Account that lets it start Research Runs without an Allowance: the owner's own Account, a tester's. Only the owner sets it, from the server console; in dev, and in production while payments are off, every Account signed up after the paying change gets it.
_Avoid_: Free plan, trial

**Stripe Event**:
One webhook event Stripe sent, stored as received on its first delivery and marked processed once dirmoon has acted on it. It is the only way dirmoon learns of a payment. An event stored but not processed (it couldn't be read) is tried again on Stripe's next delivery; one already processed changes nothing when it comes again.

### Welcome Emails

Screens and emails call them "two emails about how to use dirmoon" (the sign-up checkbox) or "two emails about using dirmoon" (the emails and the stop pages); "Welcome Email", "Agreement" and "Welcome Email Delivery" never appear on a screen.

**Welcome Emails**:
The two emails a User gets after agreeing to them with the checkbox on a landing sign-up form: the Welcome and the Guide. Each is sent only to a User who has signed in at least once and hasn't stopped them, and each at most once. Both are in English, one version for everyone, with the prices and numbers of the configured offer.
_Avoid_: Newsletter, campaign, onboarding

**Welcome**:
The first Welcome Email, due one day after the Agreement: what dirmoon answers and how to start a first research.

**Guide**:
The second and last Welcome Email, due seven days after the Agreement: four checks to make before building a business.

**Agreement**:
A User ticking the Welcome Emails checkbox when signing up; the box is never ticked for them. The time of the first Agreement is recorded on the User, and only that first time are the Welcome and the Guide scheduled from it; agreeing again changes nothing. Once a User has stopped the emails, agreeing records nothing, whether or not they agreed before.
_Avoid_: Opt-in

**Stopping**:
A User ending the Welcome Emails from the link at the bottom of either email, or from their mail program's own button. It is final: agreeing again doesn't turn them back on, and no screen does. It doesn't affect sign-in links, which still arrive when asked for.
_Avoid_: Unsubscribe, opt-out

**Welcome Email Delivery**:
The record that one Welcome Email was reserved or sent to a User, at most one per User and email, so the same email is never sent twice. It is written just before the email goes to the mail service and removed if the service refuses it.
