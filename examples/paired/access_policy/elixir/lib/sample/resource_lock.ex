defmodule Sample.ResourceLock do
  def restrict(decisions, locked, owner) do
    Enum.map(decisions, fn decision ->
      if decision.allowed and locked and not owner and decision.command != "read" do
        %{decision | allowed: false, reason: "locked"}
      else
        decision
      end
    end)
  end
end
