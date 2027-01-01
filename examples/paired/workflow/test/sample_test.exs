defmodule SampleTest do
  use ExUnit.Case, async: true

  defp response(accepted, state, attempt, reason) do
    %{
      "status" => "ok",
      "accepted" => accepted,
      "state" => state,
      "attempt" => attempt,
      "reason" => reason
    }
  end

  defp transition(state, event, attempt, max_attempts) do
    Sample.evaluate(%{
      "state" => state,
      "event" => event,
      "attempt" => attempt,
      "max_attempts" => max_attempts
    })
  end

  defp step(previous, event, max_attempts) do
    transition(previous["state"], event, previous["attempt"], max_attempts)
  end

  test "start, fail, retry, start and succeed form a two-attempt chain" do
    started = transition("queued", "start", 0, 2)
    assert started == response(true, "running", 1, "ok")

    failed = step(started, "fail", 2)
    assert failed == response(true, "failed", 1, "ok")

    retried = step(failed, "retry", 2)
    assert retried == response(true, "queued", 1, "ok")

    restarted = step(retried, "start", 2)
    assert restarted == response(true, "running", 2, "ok")

    succeeded = step(restarted, "succeed", 2)
    assert succeeded == response(true, "succeeded", 2, "ok")
    assert step(succeeded, "succeed", 2) == response(false, "succeeded", 2, "terminal")
    assert step(succeeded, "cancel", 2) == response(false, "succeeded", 2, "terminal")
  end

  test "exhaustion preserves a failed chain while cancellation still works" do
    started = transition("queued", "start", 0, 1)
    assert started == response(true, "running", 1, "ok")

    failed = step(started, "fail", 1)
    assert failed == response(true, "failed", 1, "ok")

    rejected = step(failed, "retry", 1)
    assert rejected == response(false, "failed", 1, "attempts_exhausted")
    assert step(rejected, "start", 1) == response(false, "failed", 1, "invalid_transition")

    cancelled = step(rejected, "cancel", 1)
    assert cancelled == response(true, "cancelled", 1, "ok")
    assert step(cancelled, "cancel", 1) == response(false, "cancelled", 1, "terminal")
    assert step(cancelled, "retry", 1) == response(false, "cancelled", 1, "terminal")
  end

  test "terminal states reject every known event before other rules" do
    for state <- ["succeeded", "cancelled"],
        event <- ["start", "succeed", "fail", "retry", "cancel"] do
      assert transition(state, event, 0, 0) == response(false, state, 0, "terminal")
    end
  end

  test "zero maximum exhausts starts and retries without forbidding other states" do
    assert transition("queued", "start", 0, 0) ==
             response(false, "queued", 0, "attempts_exhausted")

    assert transition("failed", "retry", 0, 0) ==
             response(false, "failed", 0, "attempts_exhausted")

    assert transition("running", "succeed", 0, 0) == response(true, "succeeded", 0, "ok")
    assert transition("running", "fail", 0, 0) == response(true, "failed", 0, "ok")
  end

  test "all other nonterminal combinations reject without mutation" do
    for {state, event} <- [
          {"queued", "succeed"},
          {"queued", "fail"},
          {"queued", "retry"},
          {"running", "start"},
          {"running", "retry"},
          {"failed", "start"},
          {"failed", "succeed"},
          {"failed", "fail"}
        ] do
      assert transition(state, event, 2, 3) == response(false, state, 2, "invalid_transition")
    end
  end

  test "every nonterminal state can cancel at the attempt boundary" do
    for state <- ["queued", "running", "failed"] do
      assert transition(state, "cancel", 3, 3) == response(true, "cancelled", 3, "ok")
    end

    assert transition("queued", "start", 3, 3) ==
             response(false, "queued", 3, "attempts_exhausted")
  end

  test "attempt counters are arbitrary precision and extra fields are ignored" do
    huge = 1_000_000_000_000_000_000_000_000_000_000_000_000

    assert Sample.evaluate(%{
             "state" => "queued",
             "event" => "start",
             "attempt" => huge,
             "max_attempts" => huge + 1,
             "extra" => %{"ignored" => [true, nil]}
           }) == response(true, "running", huge + 1, "ok")
  end

  test "malformed JSON values, missing fields and invalid ranges are domain errors" do
    valid = %{"state" => "queued", "event" => "start", "attempt" => 0, "max_attempts" => 1}
    error = %{"status" => "error", "reason" => "invalid_workflow"}

    for input <- [nil, true, false, 0, 1.5, "queued", [], [valid], %{}] do
      assert Sample.evaluate(input) == error
    end

    for field <- ["state", "event", "attempt", "max_attempts"] do
      assert Sample.evaluate(Map.delete(valid, field)) == error
    end

    for field <- ["attempt", "max_attempts"],
        value <- [nil, true, false, 0.0, "0", [], %{}] do
      assert Sample.evaluate(Map.put(valid, field, value)) == error
    end

    for field <- ["state", "event"], value <- [nil, true, false, 0, 0.0, [], %{}] do
      assert Sample.evaluate(Map.put(valid, field, value)) == error
    end

    for input <- [
          Map.put(valid, "state", "unknown"),
          Map.put(valid, "event", "unknown"),
          Map.put(valid, "attempt", -1),
          Map.put(valid, "attempt", 2),
          Map.put(valid, "max_attempts", -1),
          %{"state" => "succeeded", "event" => "unknown", "attempt" => 0, "max_attempts" => 0}
        ] do
      assert Sample.evaluate(input) == error
    end
  end
end
