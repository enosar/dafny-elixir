defmodule Sample.Calibration do
  def calibrate(values, offset, scale) do
    %{"calibrated" => Enum.map(values, fn value -> (value + offset) * scale end)}
  end
end
