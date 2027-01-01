defmodule Sample do
  def evaluate(%{"values" => values, "offset" => offset, "scale" => scale, "threshold" => threshold})
      when is_list(values) and is_integer(offset) and is_integer(scale) and
             is_integer(threshold) and threshold >= 0 do
    if Enum.all?(values, &is_integer/1) do
      # Only the boundary changes representation. Every stage runs generated
      # domain code, retaining intermediate observations in its immutable packet.
      values
      |> List.to_tuple()
      |> DafnyElixir.M_TelemetryCalibration.df_Calibrate(offset, scale)
      |> DafnyElixir.M_TelemetryFiltering.df_Filter(threshold)
      |> DafnyElixir.M_TelemetrySummary.df_Summarize()
      |> decode()
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp decode({calibrated, kept, {count, sum, minimum, maximum}}) do
    %{
      "status" => "ok",
      "calibrated" => Tuple.to_list(calibrated),
      "kept" => Tuple.to_list(kept),
      "summary" => %{"count" => count, "sum" => sum, "min" => minimum, "max" => maximum}
    }
  end

  defp invalid, do: %{"status" => "error", "reason" => "invalid_telemetry_pipeline"}
end
