defmodule BatchAdmissionSampleTest do
  use ExUnit.Case, async: true

  test "skips oversized costs and continues considering later items" do
    assert Sample.evaluate(%{"budget" => 6, "costs" => [8, 3, 5, 2, 1]}) == %{
             "status" => "ok",
             "remaining" => 0,
             "accepted" => [false, true, false, true, true]
           }
  end

  test "decisions follow original input order rather than sorting costs" do
    assert Sample.evaluate(%{"budget" => 5, "costs" => [4, 2, 1]}) == %{
             "status" => "ok",
             "remaining" => 0,
             "accepted" => [true, false, true]
           }

    assert Sample.evaluate(%{"budget" => 5, "costs" => [1, 2, 4], "ignored" => true}) == %{
             "status" => "ok",
             "remaining" => 2,
             "accepted" => [true, true, false]
           }
  end

  test "zero-cost items are admitted even with zero budget" do
    assert Sample.evaluate(%{"budget" => 0, "costs" => [0, 1, 0, 2, 0]}) == %{
             "status" => "ok",
             "remaining" => 0,
             "accepted" => [true, false, true, false, true]
           }
  end

  test "exact depletion still permits later zero-cost items" do
    assert Sample.evaluate(%{"budget" => 5, "costs" => [2, 3, 0, 1]}) == %{
             "status" => "ok",
             "remaining" => 0,
             "accepted" => [true, true, true, false]
           }
  end

  test "empty batches preserve the entire budget" do
    for budget <- [0, 17] do
      assert Sample.evaluate(%{"budget" => budget, "costs" => []}) == %{
               "status" => "ok",
               "remaining" => budget,
               "accepted" => []
             }
    end
  end

  test "budget arithmetic is exact beyond fixed-width integer limits" do
    huge = 100_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000

    assert Sample.evaluate(%{"budget" => huge, "costs" => [huge + 1, huge - 2, 3, 2, 0]}) == %{
             "status" => "ok",
             "remaining" => 0,
             "accepted" => [false, true, false, true, true]
           }
  end

  test "rejects malformed objects and invalid budgets" do
    for input <- [
          nil,
          false,
          [],
          "batch",
          12,
          %{},
          %{"costs" => []},
          %{"budget" => 1},
          %{"budget" => -1, "costs" => []},
          %{"budget" => 1.0, "costs" => []},
          %{"budget" => true, "costs" => []},
          %{"budget" => nil, "costs" => []},
          %{"budget" => "1", "costs" => []}
        ] do
      assert Sample.evaluate(input) == %{"status" => "error", "reason" => "invalid_batch"}
    end
  end

  test "rejects malformed cost containers and any invalid cost" do
    for costs <- [nil, false, 3, "1,2", %{}, [-1], [0, -1], [1.0], [true], [nil], ["2"], [[]]] do
      assert Sample.evaluate(%{"budget" => 5, "costs" => costs}) == %{
               "status" => "error",
               "reason" => "invalid_batch"
             }
    end
  end
end
