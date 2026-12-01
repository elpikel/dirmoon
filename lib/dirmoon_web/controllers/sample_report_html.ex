defmodule DirmoonWeb.SampleReportHTML do
  @moduledoc """
  The sample report's pages: one template per page under `sample_report_html/`,
  each inside the landing layout with the site's menu. Their content is fixed
  text and figures, written once from the owner's London coffee roastery
  research on 2026-12-01; nothing is read from the database and none of the
  app's report code is used.

  `page/1` gives a page's template and what the root layout puts in the
  page's head (title, description, structured data), by the last part of its
  address (`"index"` for the first page).
  """
  use DirmoonWeb, :html

  embed_templates "sample_report_html/*"

  @sample "coffee-roastery-london"
  @written_for "https://dirmoon.com"
  @share_image_alt "dirmoon: validate your business idea before you build it."

  @pages %{
    "coffee-bean-subscription" => %{
      template: :coffee_bean_subscription,
      title: "Coffee bean subscription: 1,420 searches a month in London",
      description:
        "People in London search for coffee bean subscriptions about 1,420 times a month, but 20 of 62 first-page results are businesses like yours. Hard to get in.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-bean-subscription","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-bean-subscription#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Coffee bean subscription","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-bean-subscription"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-bean-subscription#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-bean-subscription","name":"Coffee bean subscription","position":4}]}]})
    },
    "coffee-for-offices" => %{
      template: :coffee_for_offices,
      title: "Coffee for offices: 40 searches a month in London",
      description:
        "People in London search for coffee for offices about 40 times a month. The searches they type, from a real dirmoon business validation report.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-for-offices","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-for-offices#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Coffee for offices","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-for-offices"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-for-offices#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-for-offices","name":"Coffee for offices","position":4}]}]})
    },
    "coffee-roasteries-in-london" => %{
      template: :coffee_roasteries_in_london,
      title: "Coffee roasteries in London: 3,970 searches a month",
      description:
        "People in London search for coffee roasteries about 3,970 times a month, and Google's first page is mostly guides and directories. The best chance in this report.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries-in-london","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries-in-london#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Coffee roasteries in London","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries-in-london"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries-in-london#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries-in-london","name":"Coffee roasteries in London","position":4}]}]})
    },
    "coffee-roasteries" => %{
      template: :coffee_roasteries,
      title: "Coffee roasteries: 500 searches a month in London",
      description:
        "People in London search for coffee roasteries about 500 times a month, and Google's first page is mostly guides, blogs and directories. A good chance.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Coffee roasteries","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/coffee-roasteries","name":"Coffee roasteries","position":4}]}]})
    },
    "freshly-roasted-beans" => %{
      template: :freshly_roasted_beans,
      title: "Freshly roasted beans: 2,000 searches a month in London",
      description:
        "People in London search for freshly roasted beans about 2,000 times a month, but 63 of 151 first-page results are businesses like yours. Hard to get in.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/freshly-roasted-beans","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/freshly-roasted-beans#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Freshly roasted beans","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/freshly-roasted-beans"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/freshly-roasted-beans#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/freshly-roasted-beans","name":"Freshly roasted beans","position":4}]}]})
    },
    "index" => %{
      template: :index,
      title: "Coffee roastery in London: business validation report",
      description:
        "Is a coffee roastery in London a good business idea? People search for it 7,990 times a month. A real dirmoon report with the searches and who is on Google.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"A coffee roastery that ships across the country: is it a good business idea?","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2}]}]})
    },
    "searches-left-out" => %{
      template: :left_out,
      title: "Coffee roastery in London: searches left out and why",
      description:
        "The 162 searches left out of a coffee roastery research for London, grouped by reason, such as searches for another business by name.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/searches-left-out","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/searches-left-out#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"A coffee roastery that ships across the country: which searches did I leave out?","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/searches-left-out"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/searches-left-out#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/searches-left-out","name":"Searches I left out","position":3}]}]})
    },
    "storing-and-resting-freshly-roasted-beans" => %{
      template: :storing_and_resting_freshly_roasted_beans,
      title: "Storing and resting freshly roasted beans: 30 searches a month",
      description:
        "People in London search for how to store and rest freshly roasted beans about 30 times a month. The searches they type, from a real dirmoon report.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/storing-and-resting-freshly-roasted-beans","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/storing-and-resting-freshly-roasted-beans#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Storing and resting freshly roasted beans","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/storing-and-resting-freshly-roasted-beans"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/storing-and-resting-freshly-roasted-beans#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/storing-and-resting-freshly-roasted-beans","name":"Storing and resting freshly roasted beans","position":4}]}]})
    },
    "what-people-look-for" => %{
      template: :what_people_look_for,
      title: "Coffee roastery in London: what people look for on Google",
      description:
        "What people look for around a coffee roastery in London, with monthly searches for each: 2 to go for, 5 harder to get onto Google's first page.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"A coffee roastery that ships across the country: what do people look for?","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3}]}]})
    },
    "what-they-type" => %{
      template: :what_they_type,
      title: "Coffee roastery in London: 242 searches people type",
      description:
        "All 242 searches people type into Google about a coffee roastery in London, each with its monthly searches and ad click price.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-they-type","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-they-type#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"A coffee roastery that ships across the country: what do people type into Google?","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-they-type"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-they-type#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-they-type","name":"What they type","position":3}]}]})
    },
    "wholesale-freshly-roasted-beans" => %{
      template: :wholesale_freshly_roasted_beans,
      title: "Wholesale freshly roasted beans: 30 searches a month in London",
      description:
        "People in London search for wholesale freshly roasted beans about 30 times a month. The searches they type, from a real dirmoon report.",
      structured_data:
        ~s({"@context":"https:\\/\\/schema.org","@graph":[{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/wholesale-freshly-roasted-beans","@type":"WebPage","breadcrumb":{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/wholesale-freshly-roasted-beans#breadcrumb"},"datePublished":"2026-12-01","inLanguage":"en","name":"Wholesale freshly roasted beans","url":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/wholesale-freshly-roasted-beans"},{"@id":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/wholesale-freshly-roasted-beans#breadcrumb","@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/","name":"Home","position":1},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london","name":"Business validation report","position":2},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/what-people-look-for","name":"What people look for","position":3},{"@type":"ListItem","item":"https:\\/\\/dirmoon.com\\/business-validation-report\\/coffee-roastery-london\\/wholesale-freshly-roasted-beans","name":"Wholesale freshly roasted beans","position":4}]}]})
    }
  }

  @doc "The sample's name in its address."
  def sample, do: @sample

  @doc "The share image's text, the same on every page."
  def share_image_alt, do: @share_image_alt

  @doc "The page stored under `name`, or nil."
  def page(name), do: Map.get(@pages, name)

  @doc "Every page's name."
  def page_names, do: Map.keys(@pages)

  @doc """
  A page's structured data for the site at `site` (its own address, no
  trailing slash): the stored data names dirmoon.com, which is replaced, and
  the page's entry in it carries the page's title.
  """
  def structured_data(%{structured_data: json, title: title}, site) do
    json
    |> String.replace(String.replace(@written_for, "/", "\\/"), String.replace(site, "/", "\\/"))
    |> Jason.decode!()
    |> Map.update!("@graph", fn graph -> Enum.map(graph, &named(&1, title)) end)
  end

  defp named(%{"@type" => "WebPage"} = page, title), do: Map.put(page, "name", title)
  defp named(other, _title), do: other
end
