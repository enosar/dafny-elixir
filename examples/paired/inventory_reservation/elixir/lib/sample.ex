defmodule Sample do
  def evaluate(%{"stock" => stock, "commands" => commands})
      when is_integer(stock) and stock >= 0 and is_list(commands) do
    if Enum.all?(commands, &valid_command?/1) do
      commands
      |> Sample.Commands.execute(stock)
      |> Sample.Report.observe()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp valid_command?(%{"op" => operation, "quantity" => quantity})
       when operation in ["reserve", "release", "ship"] and is_integer(quantity) and quantity >= 0,
       do: true

  defp valid_command?(_command), do: false
  defp invalid, do: %{"status" => "error", "reason" => "invalid_inventory_reservation"}
end
