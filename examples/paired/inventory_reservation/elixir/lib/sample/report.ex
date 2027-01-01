defmodule Sample.Report do
  def observe({steps, {available, reserved, shipped}}) do
    {accepted, snapshots} =
      Enum.map(steps, fn {accepted, {available, reserved, shipped}} ->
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
end
