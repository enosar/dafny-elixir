defmodule RetryScheduleSampleTest do
  use ExUnit.Case, async: true

  defp input(overrides) do
    Map.merge(
      %{
        "base_delay" => 3,
        "cap" => 10,
        "max_attempts" => 5,
        "elapsed" => 2,
        "deadline" => 31,
        "outcomes" => [false, false, true, false]
      },
      overrides
    )
  end

  test "caps backoff, truncates the deadline prefix and stops on success" do
    assert Sample.evaluate(input(%{"ignored" => "metadata"})) == %{
             "status" => "ok",
             "delays" => [3, 6, 10, 10, 10],
             "scheduled" => [5, 11, 21, 31],
             "attempted" => [5, 11, 21],
             "succeeded" => true
           }
  end

  test "includes an exact deadline but never considers later outcomes after truncation" do
    command = input(%{"base_delay" => 2, "cap" => 20, "max_attempts" => 4,
                      "elapsed" => 1, "deadline" => 7, "outcomes" => [false, false, true]})

    assert Sample.evaluate(command) == %{
             "status" => "ok", "delays" => [2, 4, 8, 16],
             "scheduled" => [3, 7], "attempted" => [3, 7], "succeeded" => false
           }

    assert Sample.evaluate(Map.put(command, "deadline", 6)) == %{
             "status" => "ok", "delays" => [2, 4, 8, 16],
             "scheduled" => [3], "attempted" => [3], "succeeded" => false
           }
  end

  test "outcome order distinguishes first success, last success and all failures" do
    command = input(%{"base_delay" => 1, "cap" => 8, "max_attempts" => 4,
                      "elapsed" => 0, "deadline" => 15})

    for {outcomes, attempted, succeeded} <- [
          {[true, false, false, false], [1], true},
          {[false, false, false, true], [1, 3, 7, 15], true},
          {[false, false, false, false], [1, 3, 7, 15], false}
        ] do
      assert Sample.evaluate(Map.put(command, "outcomes", outcomes)) == %{
               "status" => "ok", "delays" => [1, 2, 4, 8],
               "scheduled" => [1, 3, 7, 15], "attempted" => attempted,
               "succeeded" => succeeded
             }
    end
  end

  test "zero base and zero cap permit equal times but not an already expired schedule" do
    for {base, cap} <- [{0, 19}, {19, 0}] do
      command = input(%{"base_delay" => base, "cap" => cap, "max_attempts" => 4,
                        "elapsed" => 9, "deadline" => 9, "outcomes" => [false, true, false]})

      assert Sample.evaluate(command) == %{
               "status" => "ok", "delays" => [0, 0, 0, 0],
               "scheduled" => [9, 9, 9, 9], "attempted" => [9, 9], "succeeded" => true
             }

      assert Sample.evaluate(Map.put(command, "elapsed", 10)) == %{
               "status" => "ok", "delays" => [0, 0, 0, 0],
               "scheduled" => [], "attempted" => [], "succeeded" => false
             }
    end
  end

  test "zero attempts and empty outcomes have different intermediate observations" do
    assert Sample.evaluate(input(%{"max_attempts" => 0})) == %{
             "status" => "ok", "delays" => [], "scheduled" => [],
             "attempted" => [], "succeeded" => false
           }

    assert Sample.evaluate(input(%{"base_delay" => 2, "cap" => 5, "max_attempts" => 3,
                                   "elapsed" => 0, "deadline" => 11, "outcomes" => []})) == %{
             "status" => "ok", "delays" => [2, 4, 5], "scheduled" => [2, 6, 11],
             "attempted" => [], "succeeded" => false
           }
  end

  test "32 attempts is an explicit inclusive bound and outcomes have no length limit" do
    assert Sample.evaluate(input(%{"base_delay" => 1, "cap" => 1, "max_attempts" => 32,
                                   "elapsed" => 0, "deadline" => 32,
                                   "outcomes" => List.duplicate(false, 31) ++ [true] ++ List.duplicate(false, 100)})) == %{
             "status" => "ok", "delays" => List.duplicate(1, 32),
             "scheduled" => Enum.to_list(1..32), "attempted" => Enum.to_list(1..32),
             "succeeded" => true
           }
  end

  test "large integer backoff and cumulative timestamps remain exact" do
    huge = 100_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000

    assert Sample.evaluate(input(%{"base_delay" => huge, "cap" => huge * 3,
                                   "max_attempts" => 4, "elapsed" => huge,
                                   "deadline" => huge * 7, "outcomes" => [false, false, true]})) == %{
             "status" => "ok", "delays" => [huge, huge * 2, huge * 3, huge * 3],
             "scheduled" => [huge * 2, huge * 4, huge * 7],
             "attempted" => [huge * 2, huge * 4, huge * 7], "succeeded" => true
           }
  end

  test "rejects malformed values, including unused nonboolean outcomes" do
    invalid = %{"status" => "error", "reason" => "invalid_retry_schedule"}
    command = input(%{})

    for value <- [nil, false, [], 1, "retry", %{}] do
      assert Sample.evaluate(value) == invalid
    end

    for key <- Map.keys(command) do
      assert Sample.evaluate(Map.delete(command, key)) == invalid
    end

    for key <- ["base_delay", "cap", "max_attempts", "elapsed", "deadline"],
        bad <- [-1, true, 1.0, "1", nil, [], %{}] do
      assert Sample.evaluate(Map.put(command, key, bad)) == invalid
    end

    assert Sample.evaluate(Map.put(command, "max_attempts", 33)) == invalid

    for bad <- [nil, false, 1, "true", %{}, [1], [nil], [true, "unused"], [false, []]] do
      assert Sample.evaluate(Map.put(command, "outcomes", bad)) == invalid
    end
  end
end
