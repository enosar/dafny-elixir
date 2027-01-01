defmodule SampleTest do
  use ExUnit.Case, async: true

  defp command(op, amount), do: %{"op" => op, "amount" => amount}

  defp ledger(balance, frozen, commands) do
    Sample.evaluate(%{"balance" => balance, "frozen" => frozen, "commands" => commands})
  end

  defp response(balance, frozen, accepted, reasons, snapshots) do
    %{
      "status" => "ok",
      "balance" => balance,
      "frozen" => frozen,
      "accepted" => accepted,
      "reasons" => reasons,
      "snapshots" => snapshots
    }
  end

  test "empty command streams preserve either initial state without an initial snapshot" do
    assert ledger(0, false, []) == response(0, false, [], [], [])
    assert ledger(17, true, []) == response(17, true, [], [], [])
  end

  test "credit and debit compose in command order with one snapshot per command" do
    commands = [command("credit", 8), command("debit", 3), command("credit", 2), command("debit", 7)]

    assert ledger(5, false, commands) ==
             response(5, false, [true, true, true, true], ["ok", "ok", "ok", "ok"], [
               [13, false], [10, false], [12, false], [5, false]
             ])
  end

  test "reordering an unfunded debit and a credit changes acceptance and final balance" do
    assert ledger(0, false, [command("debit", 5), command("credit", 5)]) ==
             response(5, false, [false, true], ["insufficient", "ok"], [[0, false], [5, false]])

    assert ledger(0, false, [command("credit", 5), command("debit", 5)]) ==
             response(0, false, [true, true], ["ok", "ok"], [[5, false], [0, false]])
  end

  test "insufficient debits are immutable and later commands recover" do
    commands = [command("debit", 3), command("credit", 2), command("debit", 4),
                command("debit", 1), command("credit", 7)]

    assert ledger(2, false, commands) ==
             response(7, false, [false, true, true, false, true],
               ["insufficient", "ok", "ok", "insufficient", "ok"],
               [[2, false], [4, false], [0, false], [0, false], [7, false]])
  end

  test "frozen reason takes precedence and unfreezing resumes rejected chains" do
    commands = [command("debit", 9), command("credit", 0), command("unfreeze", 0),
                command("debit", 2), command("credit", 3), command("freeze", 0),
                command("debit", 0), command("unfreeze", 0), command("debit", 4)]

    assert ledger(1, true, commands) ==
             response(0, false, [false, false, true, false, true, true, false, true, true],
               ["frozen", "frozen", "ok", "insufficient", "ok", "ok", "frozen", "ok", "ok"],
               [[1, true], [1, true], [1, false], [1, false], [4, false], [4, true],
                [4, true], [4, false], [0, false]])
  end

  test "freeze and unfreeze are accepted even when already in the requested state" do
    commands = [command("freeze", 0), command("freeze", 0), command("unfreeze", 0),
                command("unfreeze", 0)]

    assert ledger(6, false, commands) ==
             response(6, false, [true, true, true, true], ["ok", "ok", "ok", "ok"],
               [[6, true], [6, true], [6, false], [6, false]])
  end

  test "arbitrary precision, exact balance debit and zero commands retain exact observations" do
    huge = Integer.pow(10, 90)
    commands = [Map.put(command("credit", huge), "ignored", 1), command("debit", huge * 2),
                command("debit", 0), command("credit", 0), command("freeze", 0),
                command("credit", 0), command("unfreeze", 0)]

    input = %{"balance" => huge, "frozen" => false, "commands" => commands, "ignored" => true}

    assert Sample.evaluate(input) ==
             response(0, false, [true, true, true, true, true, false, true],
               ["ok", "ok", "ok", "ok", "ok", "frozen", "ok"],
               [[huge * 2, false], [0, false], [0, false], [0, false], [0, true],
                [0, true], [0, false]])
  end

  test "malformed inputs reject the entire stream rather than interpreting a valid prefix" do
    base = %{"balance" => 2, "frozen" => false, "commands" => []}
    malformed_commands = [nil, false, 1, [], %{}, %{"op" => "credit"},
      %{"amount" => 0}, command("unknown", 0), command("credit", -1),
      command("debit", true), command("credit", 1.0), command("freeze", 1),
      command("unfreeze", -1), command("freeze", 0.0), command(false, 0)]

    invalid_inputs = [nil, false, 3, "ledger", [], %{}, Map.delete(base, "balance"),
      Map.delete(base, "frozen"), Map.delete(base, "commands"),
      %{base | "balance" => -1}, %{base | "balance" => true}, %{base | "balance" => 2.0},
      %{base | "frozen" => 0}, %{base | "frozen" => "false"}, %{base | "commands" => %{}},
      %{base | "commands" => nil}]

    for input <- invalid_inputs do
      assert Sample.evaluate(input) == %{"status" => "error", "reason" => "invalid_ledger_commands"}
    end

    for malformed <- malformed_commands do
      input = %{base | "commands" => [command("credit", 100), malformed, command("debit", 1)]}
      assert Sample.evaluate(input) == %{"status" => "error", "reason" => "invalid_ledger_commands"}
    end
  end
end
