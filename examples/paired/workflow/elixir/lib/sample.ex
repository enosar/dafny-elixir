defmodule Sample do
  @states ["queued", "running", "succeeded", "failed", "cancelled"]
  @events ["start", "succeed", "fail", "retry", "cancel"]

  def evaluate(%{
        "state" => state,
        "event" => event,
        "attempt" => attempt,
        "max_attempts" => max_attempts
      })
      when state in @states and event in @events and is_integer(attempt) and
             is_integer(max_attempts) and attempt >= 0 and attempt <= max_attempts do
    {accepted, next_state, next_attempt, reason} =
      Sample.Policy.transition(state, event, attempt, max_attempts)

    %{
      "status" => "ok",
      "accepted" => accepted,
      "state" => next_state,
      "attempt" => next_attempt,
      "reason" => reason
    }
  end

  def evaluate(_input), do: %{"status" => "error", "reason" => "invalid_workflow"}
end
