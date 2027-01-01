defmodule SampleTest do
  use ExUnit.Case, async: true

  defp command(operation, quantity), do: %{"op" => operation, "quantity" => quantity}

  defp evaluate(stock, commands),
    do: Sample.evaluate(%{"stock" => stock, "commands" => commands})

  defp response(available, reserved, shipped, accepted, snapshots) do
    %{
      "status" => "ok",
      "available" => available,
      "reserved" => reserved,
      "shipped" => shipped,
      "accepted" => accepted,
      "snapshots" => snapshots
    }
  end

  test "reserve, ship and release transfer three independent counters in order" do
    assert evaluate(10, [command("reserve", 6), command("ship", 4), command("release", 2)]) ==
             response(6, 0, 4, [true, true, true], [[4, 6, 0], [4, 2, 4], [6, 0, 4]])
  end

  test "reordering release and ship changes later acceptance and the final inventory" do
    assert evaluate(4, [command("reserve", 3), command("release", 2), command("ship", 2)]) ==
             response(3, 1, 0, [true, true, false], [[1, 3, 0], [3, 1, 0], [3, 1, 0]])

    assert evaluate(4, [command("reserve", 3), command("ship", 2), command("release", 2)]) ==
             response(1, 1, 2, [true, true, false], [[1, 3, 0], [1, 1, 2], [1, 1, 2]])
  end

  test "rejected commands preserve snapshots and execution subsequently recovers" do
    commands = [
      command("ship", 1),
      command("reserve", 3),
      command("reserve", 2),
      command("release", 3),
      command("ship", 1),
      command("release", 1),
      command("reserve", 1)
    ]

    assert evaluate(2, commands) ==
             response(0, 1, 1, [false, false, true, false, true, true, true], [
               [2, 0, 0], [2, 0, 0], [0, 2, 0], [0, 2, 0], [0, 1, 1], [1, 0, 1], [0, 1, 1]
             ])
  end

  test "empty command lists preserve initial stock without an initial snapshot" do
    assert evaluate(0, []) == response(0, 0, 0, [], [])
    assert evaluate(11, []) == response(11, 0, 0, [], [])
  end

  test "all zero quantity commands are accepted even with no stock" do
    assert evaluate(0, [command("reserve", 0), command("release", 0), command("ship", 0)]) ==
             response(0, 0, 0, [true, true, true], [[0, 0, 0], [0, 0, 0], [0, 0, 0]])
  end

  test "exact capacity is accepted but shipped inventory cannot be reused" do
    commands = [command("reserve", 5), command("ship", 5), command("release", 1), command("reserve", 1)]

    assert evaluate(5, commands) ==
             response(0, 0, 5, [true, true, false, false], [
               [0, 5, 0], [0, 0, 5], [0, 0, 5], [0, 0, 5]
             ])
  end

  test "arbitrary precision counters and ignored extra fields survive the full chain" do
    huge = Integer.pow(10, 100)

    input = %{
      "stock" => huge,
      "ignored" => "metadata",
      "commands" => [
        Map.put(command("reserve", huge - 1), "ignored", true),
        command("release", huge - 2),
        command("reserve", 1),
        command("ship", 2)
      ]
    }

    assert Sample.evaluate(input) ==
             response(huge - 2, 0, 2, [true, true, true, true], [
               [1, huge - 1, 0], [huge - 1, 1, 0], [huge - 2, 2, 0], [huge - 2, 0, 2]
             ])
  end

  test "malformed inputs reject the entire request rather than accepting a prefix" do
    invalid = [
      nil, false, 7, "inventory", [], %{}, %{"stock" => 0}, %{"commands" => []},
      %{"stock" => -1, "commands" => []},
      %{"stock" => true, "commands" => []},
      %{"stock" => 1.0, "commands" => []},
      %{"stock" => 1, "commands" => nil},
      %{"stock" => 1, "commands" => %{}},
      %{"stock" => 1, "commands" => [nil]},
      %{"stock" => 1, "commands" => [1]},
      %{"stock" => 1, "commands" => [%{}]},
      %{"stock" => 1, "commands" => [%{"op" => "reserve"}]},
      %{"stock" => 1, "commands" => [%{"quantity" => 1}]},
      %{"stock" => 1, "commands" => [command("unknown", 0)]},
      %{"stock" => 1, "commands" => [command("Reserve", 0)]},
      %{"stock" => 1, "commands" => [command("ship", -1)]},
      %{"stock" => 1, "commands" => [command("release", true)]},
      %{"stock" => 1, "commands" => [command("reserve", 1.0)]},
      %{"stock" => 1, "commands" => [command("reserve", 1), command("ship", "1")]}
    ]

    for input <- invalid do
      assert Sample.evaluate(input) == %{"status" => "error", "reason" => "invalid_inventory_reservation"}
    end
  end
end
