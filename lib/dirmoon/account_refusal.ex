defmodule Dirmoon.AccountRefusal do
  @moduledoc """
  A paid service refusing dirmoon's own account: out of credit, login or
  key refused, billing or quota exhausted. Asking again can't help until
  the owner acts, and it is never the customer's doing.

  An adapter that recognises one returns `refused/2`'s
  `{:error, {:account_refused, …}}`, which logs one `Logger.error` line for
  the owner naming the service, its message and code, and what to do. Work
  that fails with it stops at once, without retries
  (`Dirmoon.Research.StepRunner.retry_cannot_help?/1`), and stores
  `stored_error/1`, which screens recognise (`stored?/1`) and replace with a
  plain sentence (`Dirmoon.PlainFailure`).
  """

  require Logger

  @stored_prefix "Account refused by "
  @actions %{
    "DataForSEO" => "Top up or check the DataForSEO account (credit and login)",
    "OpenAI" => "Check the OpenAI account (API key, billing and quota)"
  }

  @doc """
  Logs the refusal for the owner and returns
  `{:error, {:account_refused, %{service:, status_code:, message:}}}`.
  `service` is one of #{inspect(Map.keys(@actions))}.
  """
  def refused(service, %{status_code: status_code, message: message}) when is_map_key(@actions, service) do
    Logger.error(
      "#{service} refused the request: #{message} (#{status_code}). " <>
        "#{Map.fetch!(@actions, service)}; every research or check that needs it fails at that point until then."
    )

    {:error, {:account_refused, %{service: service, status_code: status_code, message: message}}}
  end

  @doc "The error stored for the owner: \"Account refused by DataForSEO: Payment Required. (40200)\"."
  def stored_error(%{service: service, status_code: status_code, message: message}),
    do: "#{@stored_prefix}#{service}: #{message} (#{status_code})"

  @doc "Whether a stored error is an account refusal (`stored_error/1`)."
  def stored?(error) when is_binary(error), do: String.starts_with?(error, @stored_prefix)
  def stored?(_no_error), do: false
end
