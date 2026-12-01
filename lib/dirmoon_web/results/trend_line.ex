defmodule DirmoonWeb.Results.TrendLine do
  @moduledoc """
  A Niche's monthly searches drawn as a line, with the first and last month
  and their figures under it, in the evidence of a Niche
  (`DirmoonWeb.Results.NicheEvidence`). Fewer than two months draw nothing.
  """
  use DirmoonWeb, :html

  alias Dirmoon.Format

  @width 220
  @height 56
  @top 4
  @bottom 50

  attr :id, :string, required: true, doc: "the wrapper's id; the line, first and last figures take it as a prefix"
  attr :trend, :list, required: true, doc: "the months, oldest first; fewer than two draw nothing"

  @doc "The line of monthly searches, or nothing with fewer than two months."
  def line(%{trend: []} = assigns), do: ~H""
  def line(%{trend: [_only_month]} = assigns), do: ~H""

  def line(assigns) do
    %{trend: trend} = assigns
    first = List.first(trend)
    last = List.last(trend)
    points = points(trend)

    assigns =
      assign(assigns,
        first: first,
        last: last,
        points: Enum.map_join(points, " ", &"#{coordinate(&1.x)},#{coordinate(&1.y)}"),
        end_point: List.last(points),
        width: @width,
        height: @height,
        bottom: @bottom
      )

    ~H"""
    <div id={@id} class="flex flex-col gap-2">
      <span class="text-[13px] text-on-app-muted">Searches each month, last {length(@trend)} months</span>
      <svg
        id={"#{@id}-line"}
        viewBox={"0 0 #{@width} #{@height}"}
        role="img"
        aria-label={"Monthly searches went from #{Format.integer(@first.volume)} in #{month_name(@first)} to #{Format.integer(@last.volume)} in #{month_name(@last)}"}
        class="h-[72px] w-full overflow-visible text-on-app"
      >
        <line x1="0" y1={@bottom} x2={@width} y2={@bottom} class="stroke-app-line" stroke-width="1" />
        <polyline
          points={@points}
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          stroke-linejoin="round"
          stroke-linecap="round"
        />
        <circle
          cx={coordinate(@end_point.x)}
          cy={coordinate(@end_point.y)}
          r="3.5"
          stroke="currentColor"
          stroke-width="1.5"
          class="fill-accent"
        />
      </svg>
      <div class="flex justify-between gap-3 font-mono text-[11px] text-on-app-muted">
        <span id={"#{@id}-first"}>{short_month(@first)} · {Format.integer(@first.volume)}</span>
        <span id={"#{@id}-last"}>{short_month(@last)} · {Format.integer(@last.volume)}</span>
      </div>
    </div>
    """
  end

  defp points(trend) do
    volumes = Enum.map(trend, & &1.volume)
    {lowest, highest} = Enum.min_max(volumes)
    step = @width / (length(volumes) - 1)

    volumes
    |> Enum.with_index()
    |> Enum.map(fn {volume, index} -> %{x: index * step, y: y(volume, %{lowest: lowest, highest: highest})} end)
  end

  defp y(_volume, %{lowest: same, highest: same}), do: (@top + @bottom) / 2

  defp y(volume, %{lowest: lowest, highest: highest}),
    do: @bottom - (volume - lowest) * (@bottom - @top) / (highest - lowest)

  defp coordinate(value), do: :erlang.float_to_binary(value / 1, decimals: 1)

  defp month_name(%{year: year, month: month}), do: year |> Date.new!(month, 1) |> Calendar.strftime("%B %Y")

  defp short_month(%{year: year, month: month}), do: year |> Date.new!(month, 1) |> Calendar.strftime("%b %Y")
end
