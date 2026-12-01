defmodule Dirmoon.Workers.SendWelcomeEmail do
  @moduledoc """
  Sends one Welcome Email (`Dirmoon.WelcomeEmails.deliver/2`). Built with
  `new_for/2`; its args are `"user_id"`, `"kind"` (`"welcome"` or `"guide"`)
  and `"links"` (`"app_url"`, `"stop_url"`, `"mark_url"`).

  An email sent or skipped ends the job; a refused send fails it so Oban
  retries it. With Oban's default backoff (15 seconds plus 2 to the power of
  the attempt, plus up to 10% jitter) the 17 attempts span about a day and a
  half (36 to 41 hours), long enough to outlast a mail-service outage; after
  the last one the email is not sent. A kind it doesn't know cancels the
  job. One User gets at most one waiting job of each kind.
  """
  use Oban.Worker,
    queue: :mail,
    max_attempts: 17,
    unique: [period: :infinity, fields: [:worker, :args], keys: [:user_id, :kind], states: :incomplete]

  alias Dirmoon.WelcomeEmails

  @doc """
  The job that sends the User the Welcome Email of `kind` with `links`
  (`%{app_url:, stop_url:, mark_url:}`). `options` are `Oban.Job.new/2`'s,
  such as `scheduled_at`.
  """
  def new_for(
        %{user_id: user_id, kind: kind, links: %{app_url: app_url, stop_url: stop_url, mark_url: mark_url}},
        options \\ []
      ) do
    new(
      %{
        "user_id" => user_id,
        "kind" => Atom.to_string(kind),
        "links" => %{"app_url" => app_url, "stop_url" => stop_url, "mark_url" => mark_url}
      },
      options
    )
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "kind" => kind_name, "links" => links}}) do
    case known_kind(kind_name) do
      nil -> {:cancel, :unknown_kind}
      kind -> user_id |> WelcomeEmails.deliver(%{kind: kind, links: email_links(links)}) |> settle()
    end
  end

  @impl Oban.Worker
  def timeout(_job), do: to_timeout(minute: 1)

  defp known_kind(kind_name), do: Enum.find(WelcomeEmails.kinds(), &(Atom.to_string(&1) == kind_name))

  defp email_links(%{"app_url" => app_url, "stop_url" => stop_url, "mark_url" => mark_url}) do
    %{app_url: app_url, stop_url: stop_url, mark_url: mark_url}
  end

  defp settle(:sent), do: :ok
  defp settle({:skipped, _reason}), do: :ok
  defp settle({:error, reason}), do: {:error, reason}
end
