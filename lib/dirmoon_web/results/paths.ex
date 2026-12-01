defmodule DirmoonWeb.Results.Paths do
  @moduledoc """
  The results screen's addresses: which `?view=` param opens which view
  (`answer`, `topics` for the Niches, `phrases`, `rejected`), the path of a
  view and the path of a Niche's own page, which always sits under the
  topics view (`?view=topics&niche=<id>`). An unknown or missing param
  opens the answer.
  """
  use DirmoonWeb, :verified_routes

  @view_params %{answer: "answer", niches: "topics", phrases: "phrases", rejected: "rejected"}
  @views_by_param Map.new(@view_params, fn {view, param} -> {param, view} end)

  @doc "The results screen's views."
  def views, do: Map.keys(@view_params)

  @doc "The path of one of the run's results views."
  def view(run, view), do: ~p"/app/runs/#{run}/results?#{[view: Map.fetch!(@view_params, view)]}"

  @doc "The path of one of the run's Niches on its own page, under the topics view."
  def niche(run, niche_id), do: ~p"/app/runs/#{run}/results?#{[view: Map.fetch!(@view_params, :niches), niche: niche_id]}"

  @doc "The view a `?view=` param opens: the answer for an unknown or missing one."
  def view_for_param(param), do: Map.get(@views_by_param, param, :answer)
end
