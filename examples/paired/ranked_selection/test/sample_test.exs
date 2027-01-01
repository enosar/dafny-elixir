defmodule RankedSelectionSampleTest do
  use ExUnit.Case, async: true

  @invalid %{"status" => "error", "reason" => "invalid_ranked_selection"}
  @valid %{"scores" => [4, 9, 9, -1, 7, 9], "threshold" => 4, "limit" => 3}

  test "filters before stable ranking and retains original positions in every observation" do
    assert Sample.evaluate(Map.put(@valid, "note", "ignored")) == %{
             "status" => "ok",
             "eligible" => [[0, 4], [1, 9], [2, 9], [4, 7], [5, 9]],
             "ranked" => [[1, 9], [2, 9], [5, 9], [4, 7], [0, 4]],
             "selected" => [[1, 9], [2, 9], [5, 9]]
           }
  end

  test "reordering tied scores changes their observable original indices" do
    assert Sample.evaluate(%{"scores" => [2, 8, 2, 8], "threshold" => 2, "limit" => 3}) == %{
             "status" => "ok",
             "eligible" => [[0, 2], [1, 8], [2, 2], [3, 8]],
             "ranked" => [[1, 8], [3, 8], [0, 2], [2, 2]],
             "selected" => [[1, 8], [3, 8], [0, 2]]
           }

    assert Sample.evaluate(%{"scores" => [8, 2, 8, 2], "threshold" => 2, "limit" => 3}) == %{
             "status" => "ok",
             "eligible" => [[0, 8], [1, 2], [2, 8], [3, 2]],
             "ranked" => [[0, 8], [2, 8], [1, 2], [3, 2]],
             "selected" => [[0, 8], [2, 8], [1, 2]]
           }
  end

  test "threshold equality admits negative ties and oversized limits keep all eligible items" do
    assert Sample.evaluate(%{"scores" => [-5, -2, -2, -3, 0], "threshold" => -2, "limit" => 100}) == %{
             "status" => "ok",
             "eligible" => [[1, -2], [2, -2], [4, 0]],
             "ranked" => [[4, 0], [1, -2], [2, -2]],
             "selected" => [[4, 0], [1, -2], [2, -2]]
           }
  end

  test "zero limit does not erase eligibility or ranking" do
    assert Sample.evaluate(%{"scores" => [1, 3, 2], "threshold" => 1, "limit" => 0}) == %{
             "status" => "ok",
             "eligible" => [[0, 1], [1, 3], [2, 2]],
             "ranked" => [[1, 3], [2, 2], [0, 1]],
             "selected" => []
           }
  end

  test "empty and fully filtered inputs have three empty observations" do
    expected = %{"status" => "ok", "eligible" => [], "ranked" => [], "selected" => []}
    assert Sample.evaluate(%{"scores" => [], "threshold" => -10, "limit" => 0}) == expected
    assert Sample.evaluate(%{"scores" => [-2, 0, -1], "threshold" => 1, "limit" => 9}) == expected
  end

  test "ranking handles huge signed scores and a huge limit without narrowing" do
    huge = 100_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000_000

    assert Sample.evaluate(%{
             "scores" => [-huge, huge + 1, huge, -huge, huge + 1],
             "threshold" => -huge,
             "limit" => huge
           }) == %{
             "status" => "ok",
             "eligible" => [[0, -huge], [1, huge + 1], [2, huge], [3, -huge], [4, huge + 1]],
             "ranked" => [[1, huge + 1], [4, huge + 1], [2, huge], [0, -huge], [3, -huge]],
             "selected" => [[1, huge + 1], [4, huge + 1], [2, huge], [0, -huge], [3, -huge]]
           }
  end

  test "requires the complete object and exact scalar types" do
    for input <- [nil, true, 1, "selection", [], %{}] do
      assert Sample.evaluate(input) == @invalid
    end

    for key <- Map.keys(@valid) do
      assert Sample.evaluate(Map.delete(@valid, key)) == @invalid
    end

    for key <- ["threshold", "limit"], value <- [nil, true, false, 1.0, "1", [], %{}] do
      assert Sample.evaluate(Map.put(@valid, key, value)) == @invalid
    end
  end

  test "rejects invalid score containers and elements and negative limits" do
    for value <- [nil, true, 1, "scores", %{}] do
      assert Sample.evaluate(Map.put(@valid, "scores", value)) == @invalid
    end

    for value <- [nil, true, false, 1.0, "1", [], %{}] do
      assert Sample.evaluate(Map.put(@valid, "scores", [4, value, 9])) == @invalid
    end

    assert Sample.evaluate(Map.put(@valid, "limit", -1)) == @invalid
  end
end
