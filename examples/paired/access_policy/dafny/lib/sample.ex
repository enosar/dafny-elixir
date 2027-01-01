defmodule Sample do
  @roles %{
    "viewer" => {:"AccessTypes.Role.Viewer"},
    "operator" => {:"AccessTypes.Role.Operator"},
    "admin" => {:"AccessTypes.Role.Admin"}
  }
  @commands %{
    "read" => {:"AccessTypes.Command.Read"},
    "write" => {:"AccessTypes.Command.Write"},
    "delete" => {:"AccessTypes.Command.Delete"}
  }

  def evaluate(%{
        "role" => role,
        "enabled" => enabled,
        "owner" => owner,
        "resource_locked" => locked,
        "commands" => commands
      })
      when is_map_key(@roles, role) and is_boolean(enabled) and is_boolean(owner) and
             is_boolean(locked) and is_list(commands) do
    if Enum.all?(commands, &Map.has_key?(@commands, &1)) do
      commands
      |> Enum.map(&Map.fetch!(@commands, &1))
      |> List.to_tuple()
      |> DafnyElixir.M_AccessRole.df_Grant(Map.fetch!(@roles, role))
      |> DafnyElixir.M_AccessAccount.df_Restrict(enabled)
      |> DafnyElixir.M_AccessResourceLock.df_Restrict(locked, owner)
      |> report()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp report(decisions) do
    rows =
      decisions
      |> Tuple.to_list()
      |> Enum.map(fn
        {:"AccessTypes.Decision.Decision", command, role, account, allowed, reason}
        when command in [
               {:"AccessTypes.Command.Read"},
               {:"AccessTypes.Command.Write"},
               {:"AccessTypes.Command.Delete"}
             ] and is_boolean(role) and is_boolean(account) and is_boolean(allowed) ->
          {role, account, allowed, decode_reason(reason)}
      end)

    %{
      "status" => "ok",
      "role_allowed" => Enum.map(rows, &elem(&1, 0)),
      "account_allowed" => Enum.map(rows, &elem(&1, 1)),
      "allowed" => Enum.map(rows, &elem(&1, 2)),
      "reasons" => Enum.map(rows, &elem(&1, 3))
    }
  end

  defp decode_reason({:"AccessTypes.Reason.Ok"}), do: "ok"
  defp decode_reason({:"AccessTypes.Reason.RoleDenied"}), do: "role"
  defp decode_reason({:"AccessTypes.Reason.Disabled"}), do: "disabled"
  defp decode_reason({:"AccessTypes.Reason.Locked"}), do: "locked"

  defp invalid, do: %{"status" => "error", "reason" => "invalid_access_policy"}
end
