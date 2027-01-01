defmodule Sample.Policy do
  def transition(state, _event, attempt, _max_attempts)
      when state in ["succeeded", "cancelled"],
      do: {false, state, attempt, "terminal"}

  def transition("queued", "start", attempt, max_attempts) when attempt < max_attempts,
    do: {true, "running", attempt + 1, "ok"}

  def transition("queued", "start", attempt, _max_attempts),
    do: {false, "queued", attempt, "attempts_exhausted"}

  def transition("running", "succeed", attempt, _max_attempts),
    do: {true, "succeeded", attempt, "ok"}

  def transition("running", "fail", attempt, _max_attempts),
    do: {true, "failed", attempt, "ok"}

  def transition("failed", "retry", attempt, max_attempts) when attempt < max_attempts,
    do: {true, "queued", attempt, "ok"}

  def transition("failed", "retry", attempt, _max_attempts),
    do: {false, "failed", attempt, "attempts_exhausted"}

  def transition(_state, "cancel", attempt, _max_attempts),
    do: {true, "cancelled", attempt, "ok"}

  def transition(state, _event, attempt, _max_attempts),
    do: {false, state, attempt, "invalid_transition"}
end
