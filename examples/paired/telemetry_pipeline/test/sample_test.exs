defmodule TelemetryPipelineSampleTest do
  use ExUnit.Case, async: true

  test "calibration precedes filtering and summary observes only survivors" do
    assert Sample.evaluate(%{
             "values" => [-3, -1, 0, 2, 5],
             "offset" => 1,
             "scale" => 2,
             "threshold" => 4
           }) == %{
             "status" => "ok",
             "calibrated" => [-4, 0, 2, 6, 12],
             "kept" => [-4, 6, 12],
             "summary" => %{"count" => 3, "sum" => 14, "min" => -4, "max" => 12}
           }
  end

  test "negative scaling preserves duplicate and input order rather than sorting" do
    for {values, calibrated, kept} <- [
          {[-4, 1, -4, 3], [15, 0, 15, -6], [15, 15, -6]},
          {[3, -4, 1, -4], [-6, 15, 0, 15], [-6, 15, 15]}
        ] do
      assert Sample.evaluate(%{
               "values" => values,
               "offset" => -1,
               "scale" => -3,
               "threshold" => 6,
               "ignored" => true
             }) == %{
               "status" => "ok",
               "calibrated" => calibrated,
               "kept" => kept,
               "summary" => %{"count" => 3, "sum" => 24, "min" => -6, "max" => 15}
             }
    end
  end

  test "threshold is inclusive for both signs and filtering continues after omissions" do
    assert Sample.evaluate(%{
             "values" => [-6, -2, -1, 0, 1, 2, 6],
             "offset" => 0,
             "scale" => 1,
             "threshold" => 2
           }) == %{
             "status" => "ok",
             "calibrated" => [-6, -2, -1, 0, 1, 2, 6],
             "kept" => [-6, -2, 2, 6],
             "summary" => %{"count" => 4, "sum" => 0, "min" => -6, "max" => 6}
           }
  end

  test "zero scale retains zeros only at a zero threshold" do
    for {threshold, kept, count} <- [{0, [0, 0, 0], 3}, {1, [], 0}] do
      assert Sample.evaluate(%{
               "values" => [9, -8, 0],
               "offset" => 5,
               "scale" => 0,
               "threshold" => threshold
             }) == %{
               "status" => "ok",
               "calibrated" => [0, 0, 0],
               "kept" => kept,
               "summary" => %{"count" => count, "sum" => 0, "min" => 0, "max" => 0}
             }
    end
  end

  test "empty streams and entirely filtered streams have zero extrema" do
    for {values, calibrated} <- [{[], []}, {[1, 2, -3], [2, 3, -2]}] do
      assert Sample.evaluate(%{
               "values" => values,
               "offset" => 1,
               "scale" => 1,
               "threshold" => 4
             }) == %{
               "status" => "ok",
               "calibrated" => calibrated,
               "kept" => [],
               "summary" => %{"count" => 0, "sum" => 0, "min" => 0, "max" => 0}
             }
    end
  end

  test "signed calibration and aggregation use arbitrary precision" do
    huge = 100_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000
    square = huge * huge

    assert Sample.evaluate(%{
             "values" => [2 * huge, huge, -huge, 0],
             "offset" => -huge,
             "scale" => huge,
             "threshold" => square
           }) == %{
             "status" => "ok",
             "calibrated" => [square, 0, -2 * square, -square],
             "kept" => [square, -2 * square, -square],
             "summary" => %{
               "count" => 3,
               "sum" => -2 * square,
               "min" => -2 * square,
               "max" => square
             }
           }
  end

  test "rejects incomplete objects and noninteger parameters without coercion" do
    base = %{"values" => [1, -2], "offset" => 0, "scale" => 1, "threshold" => 0}
    malformed = [nil, false, [], 17, "telemetry", %{}]
    missing = for key <- Map.keys(base), do: Map.delete(base, key)

    invalid_parameters =
      for key <- ["offset", "scale", "threshold"], bad <- [nil, true, false, 1.0, "1", [], %{}] do
        Map.put(base, key, bad)
      end

    for input <- malformed ++ missing ++ invalid_parameters ++ [Map.put(base, "threshold", -1)] do
      assert Sample.evaluate(input) == %{
               "status" => "error",
               "reason" => "invalid_telemetry_pipeline"
             }
    end
  end

  test "rejects malformed value containers and even a single noninteger member" do
    for values <- [nil, false, 1, "1,2", %{}, [true], [nil], [1.0], ["2"], [[]], [1, %{}, -2]] do
      assert Sample.evaluate(%{
               "values" => values,
               "offset" => 0,
               "scale" => 1,
               "threshold" => 0
             }) == %{
               "status" => "error",
               "reason" => "invalid_telemetry_pipeline"
             }
    end
  end
end
