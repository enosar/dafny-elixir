defmodule SampleTest do
  use ExUnit.Case, async: true

  defp evaluate(role, enabled, owner, locked, commands) do
    Sample.evaluate(%{
      "role" => role,
      "enabled" => enabled,
      "owner" => owner,
      "resource_locked" => locked,
      "commands" => commands
    })
  end

  defp response(role, account, allowed, reasons) do
    %{
      "status" => "ok",
      "role_allowed" => role,
      "account_allowed" => account,
      "allowed" => allowed,
      "reasons" => reasons
    }
  end

  test "an enabled administrator retains every grant in command order" do
    assert evaluate("admin", true, false, false, ["delete", "read", "write", "delete"]) ==
             response([true, true, true, true], [true, true, true, true],
               [true, true, true, true], ["ok", "ok", "ok", "ok"])
  end

  test "viewer denials persist through owner bypass and do not stop subsequent reads" do
    assert evaluate("viewer", true, true, true, ["write", "read", "delete", "read"]) ==
             response([false, true, false, true], [false, true, false, true],
               [false, true, false, true], ["role", "ok", "role", "ok"])
  end

  test "the resource lock preserves reads and role denials with exact intermediates" do
    assert evaluate("operator", true, false, true, ["delete", "write", "read", "write"]) ==
             response([false, true, true, true], [false, true, true, true],
               [false, false, true, false], ["role", "locked", "ok", "locked"])

    assert evaluate("operator", true, false, true, ["read", "write", "delete"]) ==
             response([true, true, false], [true, true, false],
               [true, false, false], ["ok", "locked", "role"])
  end

  test "disabled overrides both role and lock denials for every role" do
    for {role, grants} <- [
          {"viewer", [true, false, false]},
          {"operator", [true, true, false]},
          {"admin", [true, true, true]}
        ], owner <- [false, true], locked <- [false, true] do
      assert evaluate(role, false, owner, locked, ["read", "write", "delete"]) ==
               response(grants, [false, false, false], [false, false, false],
                 ["disabled", "disabled", "disabled"])
    end
  end

  test "ownership removes only lock denials and never grants a role permission" do
    commands = ["write", "delete", "read"]

    assert evaluate("operator", true, false, true, commands) ==
             response([true, false, true], [true, false, true],
               [false, false, true], ["locked", "role", "ok"])

    assert evaluate("operator", true, true, true, commands) ==
             response([true, false, true], [true, false, true],
               [true, false, true], ["ok", "role", "ok"])

    assert evaluate("operator", true, false, false, commands) ==
             response([true, false, true], [true, false, true],
               [true, false, true], ["ok", "role", "ok"])
  end

  test "empty input has empty observations under every policy combination" do
    for role <- ["viewer", "operator", "admin"], enabled <- [false, true],
        owner <- [false, true], locked <- [false, true] do
      assert evaluate(role, enabled, owner, locked, []) == response([], [], [], [])
    end
  end

  test "long repeated command chains retain cardinality and recover after each denial" do
    commands = List.duplicate(["delete", "write", "read"], 120) |> List.flatten()

    assert evaluate("admin", true, false, true, commands) ==
             response(
               List.duplicate(true, 360),
               List.duplicate(true, 360),
               List.duplicate([false, false, true], 120) |> List.flatten(),
               List.duplicate(["locked", "locked", "ok"], 120) |> List.flatten()
             )
  end

  test "malformed inputs reject the whole chain while unrelated extra fields are ignored" do
    valid = %{
      "role" => "operator",
      "enabled" => true,
      "owner" => false,
      "resource_locked" => false,
      "commands" => ["write", "delete", "read"]
    }

    assert Sample.evaluate(Map.put(valid, "extra", Integer.pow(10, 100))) ==
             response([true, false, true], [true, false, true],
               [true, false, true], ["ok", "role", "ok"])

    invalid = [nil, false, [], 1, "access", %{}]
    missing = Enum.map(Map.keys(valid), &Map.delete(valid, &1))

    replacements =
      for {key, values} <- [
            {"role", [nil, false, 0, [], %{}, "superuser", "Admin"]},
            {"enabled", [0, 1, "true", nil, [], %{}]},
            {"owner", [0, 1, "false", nil, [], %{}]},
            {"resource_locked", [0, 1, "true", nil, [], %{}]},
            {"commands", [nil, false, 0, "read", %{}, ["read", "unknown"],
              ["read", 1], ["read", true], [nil], [[]], [%{}]]}
          ], value <- values do
        Map.put(valid, key, value)
      end

    for input <- invalid ++ missing ++ replacements do
      assert Sample.evaluate(input) == %{"status" => "error", "reason" => "invalid_access_policy"}
    end
  end
end
