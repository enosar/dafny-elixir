defmodule Sample.Account do
  def restrict(decisions, enabled) do
    Enum.map(decisions, fn decision ->
      %{
        decision
        | account_allowed: enabled and decision.allowed,
          allowed: enabled and decision.allowed,
          reason: if(enabled, do: decision.reason, else: "disabled")
      }
    end)
  end
end
