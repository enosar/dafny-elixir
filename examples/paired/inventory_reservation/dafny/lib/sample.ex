defmodule Sample do
  @codes %{"reserve" => 0, "release" => 1, "ship" => 2}

  def evaluate(%{"stock" => stock, "commands" => commands})
      when is_integer(stock) and stock >= 0 and is_list(commands) do
    if Enum.all?(commands, &valid_command?/1) do
      commands
      |> Enum.map(fn command -> {Map.fetch!(@codes, command["op"]), command["quantity"]} end)
      |> Enum.unzip()
      |> then(fn {codes, quantities} ->
        DafnyElixir.M_InventoryCommands.df_Decode(List.to_tuple(codes), List.to_tuple(quantities))
      end)
      |> DafnyElixir.M_InventoryCommands.df_Execute(stock)
      |> DafnyElixir.M_InventoryReport.df_Observe(stock)
      |> decode_report()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp valid_command?(%{"op" => operation, "quantity" => quantity})
       when operation in ["reserve", "release", "ship"] and is_integer(quantity) and quantity >= 0,
       do: true

  defp valid_command?(_command), do: false

  defp decode_report(report) do
    [{available, reserved, shipped} | rows] = Tuple.to_list(report)

    {accepted, snapshots} =
      Enum.map(rows, fn {decision, available, reserved, shipped} ->
        accepted =
          case decision do
            0 -> false
            1 -> true
          end

        {accepted, [available, reserved, shipped]}
      end)
      |> Enum.unzip()

    %{
      "status" => "ok",
      "available" => available,
      "reserved" => reserved,
      "shipped" => shipped,
      "accepted" => accepted,
      "snapshots" => snapshots
    }
  end

  defp invalid, do: %{"status" => "error", "reason" => "invalid_inventory_reservation"}
end
