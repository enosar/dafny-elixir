defmodule Sample do
  @operations %{"credit" => 0, "debit" => 1, "freeze" => 2, "unfreeze" => 3}

  def evaluate(%{"balance" => balance, "frozen" => frozen, "commands" => commands})
      when is_integer(balance) and balance >= 0 and is_boolean(frozen) and is_list(commands) do
    if Enum.all?(commands, &valid_command?/1) do
      commands
      |> Enum.map(fn %{"op" => operation, "amount" => amount} ->
        {Map.fetch!(@operations, operation), amount}
      end)
      |> List.to_tuple()
      |> DafnyElixir.M_LedgerInterpreter.df_Execute(balance, frozen)
      |> DafnyElixir.M_LedgerReport.df_Observe()
      |> decode()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp valid_command?(%{"op" => op, "amount" => amount})
       when op in ["credit", "debit"] and is_integer(amount) and amount >= 0,
       do: true

  defp valid_command?(%{"op" => op, "amount" => amount})
       when op in ["freeze", "unfreeze"] and is_integer(amount) and amount == 0,
       do: true

  defp valid_command?(_command), do: false

  defp decode(observations) do
    [{balance, frozen} | rows] = Tuple.to_list(observations)

    %{
      "status" => "ok",
      "balance" => balance,
      "frozen" => boolean(frozen),
      "accepted" => Enum.map(rows, fn {accepted, _reason, _balance, _frozen} -> boolean(accepted) end),
      "reasons" => Enum.map(rows, fn {_accepted, reason, _balance, _frozen} -> reason(reason) end),
      "snapshots" =>
        Enum.map(rows, fn {_accepted, _reason, next_balance, next_frozen} ->
          [next_balance, boolean(next_frozen)]
        end)
    }
  end

  defp boolean(0), do: false
  defp boolean(1), do: true
  defp reason(0), do: "ok"
  defp reason(1), do: "frozen"
  defp reason(2), do: "insufficient"
  defp invalid, do: %{"status" => "error", "reason" => "invalid_ledger_commands"}
end
