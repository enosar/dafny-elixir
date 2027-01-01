defmodule SampleTest do
  use ExUnit.Case, async: true

  @invalid %{"status" => "error", "reason" => "invalid_round_robin"}

  test "rolls over from a nonzero start and reports loads in worker order" do
    assert Sample.evaluate(%{"workers" => 3, "start" => 2, "jobs" => [10, 20, 30, 40, 50], "extra" => true}) ==
             %{
               "status" => "ok",
               "assignments" => [[10, 2], [20, 0], [30, 1], [40, 2], [50, 0]],
               "loads" => [2, 1, 2],
               "next" => 1
             }
  end

  test "preserves original job order and repeated negative identifiers" do
    assert Sample.evaluate(%{"workers" => 2, "start" => 1, "jobs" => [-5, 9, -5, 9, -5]}) ==
             %{
               "status" => "ok",
               "assignments" => [[-5, 1], [9, 0], [-5, 1], [9, 0], [-5, 1]],
               "loads" => [2, 3],
               "next" => 0
             }

    assert Sample.evaluate(%{"workers" => 2, "start" => 1, "jobs" => [9, -5, 9, -5, -5]}) ==
             %{
               "status" => "ok",
               "assignments" => [[9, 1], [-5, 0], [9, 1], [-5, 0], [-5, 1]],
               "loads" => [2, 3],
               "next" => 0
             }
  end

  test "empty batches preserve every valid continuation cursor" do
    for workers <- 1..16, start <- 0..(workers - 1) do
      assert Sample.evaluate(%{"workers" => workers, "start" => start, "jobs" => []}) ==
               %{
                 "status" => "ok",
                 "assignments" => [],
                 "loads" => List.duplicate(0, workers),
                 "next" => start
               }
    end
  end

  test "one worker preserves arbitrary precision signed identifiers" do
    huge = Integer.pow(10, 90)

    assert Sample.evaluate(%{"workers" => 1, "start" => 0, "jobs" => [huge, -huge, 0, huge]}) ==
             %{
               "status" => "ok",
               "assignments" => [[huge, 0], [-huge, 0], [0, 0], [huge, 0]],
               "loads" => [4],
               "next" => 0
             }
  end

  test "the sixteen-worker upper bound routes beyond a complete cycle" do
    assert Sample.evaluate(%{"workers" => 16, "start" => 15, "jobs" => Enum.to_list(0..17)}) ==
             %{
               "status" => "ok",
               "assignments" => [
                 [0, 15], [1, 0], [2, 1], [3, 2], [4, 3], [5, 4],
                 [6, 5], [7, 6], [8, 7], [9, 8], [10, 9], [11, 10],
                 [12, 11], [13, 12], [14, 13], [15, 14], [16, 15], [17, 0]
               ],
               "loads" => [2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2],
               "next" => 1
             }
  end

  test "reported cursors resume routing across empty and nonempty batches" do
    first = Sample.evaluate(%{"workers" => 3, "start" => 1, "jobs" => [7, 8]})
    assert first == %{"status" => "ok", "assignments" => [[7, 1], [8, 2]], "loads" => [0, 1, 1], "next" => 0}

    empty = Sample.evaluate(%{"workers" => 3, "start" => first["next"], "jobs" => []})
    assert empty == %{"status" => "ok", "assignments" => [], "loads" => [0, 0, 0], "next" => 0}

    assert Sample.evaluate(%{"workers" => 3, "start" => empty["next"], "jobs" => [9, 10, 11, 12]}) ==
             %{
               "status" => "ok",
               "assignments" => [[9, 0], [10, 1], [11, 2], [12, 0]],
               "loads" => [2, 1, 1],
               "next" => 1
             }
  end

  test "rejects missing fields, nonintegers, and out-of-range worker parameters" do
    valid = %{"workers" => 3, "start" => 0, "jobs" => []}

    for value <- [nil, true, false, 1, "routing", [], %{}] do
      assert Sample.evaluate(value) == @invalid
    end

    for key <- ["workers", "start", "jobs"] do
      assert Sample.evaluate(Map.delete(valid, key)) == @invalid
    end

    for workers <- [nil, true, false, 1.0, "3", [], %{}, -1, 0, 17, Integer.pow(10, 80)] do
      assert Sample.evaluate(Map.put(valid, "workers", workers)) == @invalid
    end

    for start <- [nil, true, false, 0.0, "0", [], %{}, -1, 3, Integer.pow(10, 80)] do
      assert Sample.evaluate(Map.put(valid, "start", start)) == @invalid
    end
  end

  test "rejects malformed jobs without partially routing and then recovers" do
    for jobs <- [nil, true, 0, "jobs", %{}, [false], [1.0], [nil], ["1"], [[]], [%{}], [4, 5, false, 6]] do
      assert Sample.evaluate(%{"workers" => 2, "start" => 0, "jobs" => jobs}) == @invalid
    end

    assert Sample.evaluate(%{"workers" => 2, "start" => 0, "jobs" => [4, 5, 6]}) ==
             %{"status" => "ok", "assignments" => [[4, 0], [5, 1], [6, 0]], "loads" => [2, 1], "next" => 1}
  end
end
