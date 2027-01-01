defmodule Sample do
  def evaluate(%{"values" => values, "offset" => offset, "scale" => scale, "threshold" => threshold})
      when is_list(values) and is_integer(offset) and is_integer(scale) and
             is_integer(threshold) and threshold >= 0 do
    if Enum.all?(values, &is_integer/1) do
      values
      |> Sample.Calibration.calibrate(offset, scale)
      |> Sample.Filtering.filter(threshold)
      |> Sample.Summary.summarize()
      |> Map.put("status", "ok")
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp invalid, do: %{"status" => "error", "reason" => "invalid_telemetry_pipeline"}
end
