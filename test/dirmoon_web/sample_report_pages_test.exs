defmodule DirmoonWeb.SampleReportPagesTest do
  use ExUnit.Case, async: true

  @pages_dir Application.app_dir(:dirmoon, "priv/sample_report_pages")
  @site "https://dirmoon.com"
  @forbidden [~r/csrf/, ~r/phx-click/, ~r/phx-hook/, ~r/data-phx-/, ~r/<form/, ~r{href="/app[/"]}]

  test "each stored sample page has one h1, a title and its canonical address, and nothing that needs the app" do
    for file <- pages() do
      html = File.read!(Path.join(@pages_dir, file))
      document = LazyHTML.from_document(html)

      assert {file, count(document, "h1"), count(document, "title")} == {file, 1, 1}

      assert {file, document |> LazyHTML.query("link[rel=canonical]") |> LazyHTML.attribute("href")} ==
               {file, [@site <> address(file)]}

      assert {file, Enum.filter(@forbidden, &Regex.match?(&1, html))} == {file, []}
    end
  end

  test "the sitemap lists the landing page and every stored sample page" do
    sitemap = :dirmoon |> Application.app_dir("priv/static/sitemap.xml") |> File.read!() |> LazyHTML.from_fragment()
    locations = sitemap |> LazyHTML.query("url loc") |> Enum.map(&LazyHTML.text/1)

    assert Enum.sort(locations) ==
             Enum.sort([@site <> "/" | Enum.map(pages(), &(@site <> address(&1)))])
  end

  defp pages do
    for sample <- File.ls!(@pages_dir), file <- File.ls!(Path.join(@pages_dir, sample)), do: Path.join(sample, file)
  end

  defp address(file) do
    case Path.split(Path.rootname(file)) do
      [sample, "index"] -> "/business-validation-report/" <> sample
      [sample, page] -> "/business-validation-report/#{sample}/#{page}"
    end
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
