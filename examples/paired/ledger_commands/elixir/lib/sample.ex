defmodule Sample do
  def evaluate(%{"balance" => balance, "frozen" => frozen, "commands" => commands})
      when is_integer(balance) and balance >= 0 and is_boolean(frozen) and is_list(commands) do
    if Enum.all?(commands, &valid_command?/1) do
      commands
      |> Sample.Interpreter.execute(balance, frozen)
      |> Sample.Report.observe()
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
  defp invalid, do: %{"status" => "error", "reason" => "invalid_ledger_commands"}
end
