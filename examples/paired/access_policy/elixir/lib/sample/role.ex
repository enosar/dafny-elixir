defmodule Sample.Role do
  def grant(commands, role) do
    Enum.map(commands, fn command ->
      allowed =
        case {role, command} do
          {_, "read"} -> true
          {"admin", _} -> true
          {"operator", "write"} -> true
          _ -> false
        end

      %{
        command: command,
        role_allowed: allowed,
        account_allowed: allowed,
        allowed: allowed,
        reason: if(allowed, do: "ok", else: "role")
      }
    end)
  end
end
