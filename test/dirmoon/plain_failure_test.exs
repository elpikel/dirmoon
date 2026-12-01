defmodule Dirmoon.PlainFailureTest do
  use ExUnit.Case, async: true

  alias Dirmoon.PlainFailure

  test "dirmoon's own plain sentences are shown as the cause" do
    for error <- [
          PlainFailure.interrupted(:step),
          PlainFailure.interrupted(:site_scan),
          PlainFailure.interrupted(:price_check),
          PlainFailure.site_not_opened(),
          PlainFailure.step_reason(:no_seeds),
          PlainFailure.step_reason(:no_real_phrases),
          PlainFailure.step_reason(:nothing_to_sort),
          PlainFailure.step_reason(:no_niche)
        ] do
      assert PlainFailure.cause(error) == error
    end
  end

  test "a service's message, a missing setting, an exception or no error is never shown" do
    for error <- [
          "DataForSEO: Invalid Field: 'keywords'. Keyword text has invalid characters or symbols: 'starbucks reserve ™'.",
          "OpenAI: HTTP 500",
          "No OpenAI API key",
          "Unexpected error: :timeout",
          nil
        ] do
      assert PlainFailure.cause(error) == nil
    end
  end

  test "resuming won't help a Step that has nothing to work on, and helps anything else" do
    for key <- [:no_seeds, :no_real_phrases, :nothing_to_sort] do
      refute PlainFailure.resume_helps?(PlainFailure.step_reason(key))
    end

    for error <- [PlainFailure.step_reason(:no_niche), PlainFailure.interrupted(:step), "OpenAI: HTTP 500", nil] do
      assert PlainFailure.resume_helps?(error)
    end
  end

  test "a paid service refusing dirmoon's own account reads as a plain sentence, and resuming later can help" do
    error = "Account refused by DataForSEO: Payment Required. (40200)"

    assert PlainFailure.cause(error) ==
             "dirmoon has a technical problem right now, so I couldn't finish. The work done so far is kept. Please try again later."

    assert PlainFailure.resume_helps?(error)
    refute Dirmoon.AccountRefusal.stored?(nil)
  end
end
