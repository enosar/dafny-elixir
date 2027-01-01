defmodule Sample do
  @roles ["viewer", "operator", "admin"]
  @commands ["read", "write", "delete"]

  def evaluate(%{
        "role" => role,
        "enabled" => enabled,
        "owner" => owner,
        "resource_locked" => locked,
        "commands" => commands
      })
      when role in @roles and is_boolean(enabled) and is_boolean(owner) and
             is_boolean(locked) and is_list(commands) do
    if Enum.all?(commands, &(&1 in @commands)) do
      commands
      |> Sample.Role.grant(role)
      |> Sample.Account.restrict(enabled)
      |> Sample.ResourceLock.restrict(locked, owner)
      |> report()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp report(decisions) do
    %{
      "status" => "ok",
      "role_allowed" => Enum.map(decisions, & &1.role_allowed),
      "account_allowed" => Enum.map(decisions, & &1.account_allowed),
      "allowed" => Enum.map(decisions, & &1.allowed),
      "reasons" => Enum.map(decisions, & &1.reason)
    }
  end

  defp invalid, do: %{"status" => "error", "reason" => "invalid_access_policy"}
end
