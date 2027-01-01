defmodule Sample do
  @state_codes %{
    "queued" => 0,
    "running" => 1,
    "succeeded" => 2,
    "failed" => 3,
    "cancelled" => 4
  }
  @event_codes %{"start" => 0, "succeed" => 1, "fail" => 2, "retry" => 3, "cancel" => 4}
  @states {"queued", "running", "succeeded", "failed", "cancelled"}
  @reasons {"ok", "terminal", "attempts_exhausted", "invalid_transition"}

  def evaluate(%{
        "state" => state,
        "event" => event,
        "attempt" => attempt,
        "max_attempts" => max_attempts
      })
      when is_map_key(@state_codes, state) and is_map_key(@event_codes, event) and
             is_integer(attempt) and is_integer(max_attempts) and attempt >= 0 and
             attempt <= max_attempts do
    {accepted, next_state, next_attempt, reason} =
      DafnyElixir.M_Workflow.df_Observe(
        Map.fetch!(@state_codes, state),
        Map.fetch!(@event_codes, event),
        attempt,
        max_attempts
      )

    %{
      "status" => "ok",
      "accepted" =>
        case accepted do
          0 -> false
          1 -> true
        end,
      "state" => elem(@states, next_state),
      "attempt" => next_attempt,
      "reason" => elem(@reasons, reason)
    }
  end

  def evaluate(_input), do: %{"status" => "error", "reason" => "invalid_workflow"}
end
