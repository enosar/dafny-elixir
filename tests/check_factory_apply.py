#!/usr/bin/env python3
"""Factory application: official values, opaque native effects and publication safety."""
from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from check_advanced import compile_command, observations, require, run
from check_sequences import ORACLE as SEQUENCE_ORACLE

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
SOURCE = ROOT / "examples/optimization/FactoryApply.dfy"
ORACLE = SEQUENCE_ORACLE.replace('("SequenceKernels", "SequenceClients")',
                                 '("FactoryClients", "FactoryDepth", "CallHeavy")')


def depth_source(scratch: Path) -> Path:
    """Finite chains and branching creators exercise expansion limits by behavior only."""
    declarations = ["  function Chain0(a: int): int -> int { (x: int) => a + x }",
                    "  function Branch0(a: int): int -> int { (x: int) => a + x }"]
    for depth in range(1, 97):
        declarations.append(f"  function Chain{depth}(a: int): int -> int {{ "
                            f"(x: int) => Chain{depth - 1}(a + 1)(x + 2) }}")
    for depth in range(1, 10):
        declarations.append(f"  function Branch{depth}(a: int): int -> int {{ "
                            f"(x: int) => Branch{depth - 1}(a + 1)(x + 2) + "
                            f"Branch{depth - 1}(a - 1)(x - 2) }}")
    declarations.append("  function Values(n: int): seq<int> { [Chain96(n)(n + 1), Branch9(n)(n - 1)] }")
    source = scratch / "FactoryDepth.dfy"
    source.write_text("module FactoryDepth {\n" + "\n".join(declarations) + "\n}\n", encoding="utf-8")
    return source


def value_cases():
    cases = []

    def add(function, args, expected, module="FactoryClients"):
        cases.append({"id": f"{module}.{function}:{len(cases)}", "module": module,
                      "function": function, "args": args, "expected": expected})

    for n in (-10**100, -31, -2, -1, 0, 1, 2, 19, 10**100):
        add("Arithmetic", [n], [1111 * n + 123, -8 * n - 36, 6 * n + 8, 11 * n])
        add("Repeated", [n], [1000 * n + 123, 100 * n + 4056, 10 * n + 7809, -891 * n])
        add("Shadow", [n, n - 7], 100001 * n + 1100 * (n - 7) + 999)
        add("GenericInt", [n, n + 5], 2 * n - 5)
        add("Unknown", [n], 1111 * n + 123)
        add("Adjacent", [n], [(n + 2 if n >= 1 else -n - 2) + n + 3, 21 * n + 1])
        add("Values", [n], [2 * n + 289, 512 * (2 * n - 1)], "FactoryDepth")
    for a in (False, True):
        for b in (False, True):
            add("GenericBool", [a, b], a != b)
    for a, b in (([], []), ([1, -2], []), ([], [3]), ([10**100, -4], [-10**100, 0])):
        add("GenericTuple", [a, b], a + b)
    for xs in ([], [4], [4, -2, 7], [-10**100, 0, 10**100], list(range(-8, 9))):
        for state in (-10**100, -3, 0, 11, 10**100):
            length = len(xs)
            add("Mapped", [xs, state],
                [state + i + value + 100 * (length - i - 1) for i, value in enumerate(xs)])
            add("Folded", [xs, state], state + sum(xs) + 50 * length * (length - 1))
            add("CursorMap", [xs, state], [state + value + length for value in xs])
            add("CursorFold", [xs, state], length * state + sum(xs) + length * (length + 1) // 2)
            add("DeferredValues", [xs, state, -17],
                [state + i + 10 * (length - i) + value - 17 for i, value in enumerate(xs)])
    for n in (0, 1, 2, 3, 17, 64, 257):
        add("RecursiveValue", [n], -2 * n)
    sys.path.insert(0, str(ROOT / "tools"))
    from profile_generated import call_heavy_expected
    huge = 10**80
    for values, seed, start in (
        ([], huge, -huge),
        ([4, -2, 7, 0], -11, -9),
        (list(range(-8, 9)), 23, 6),
        ([-huge, huge + 3, 0, 17, -23], huge + 7, -huge + 1),
    ):
        add("Run", [values, seed, start], call_heavy_expected(values, seed, start), "CallHeavy")
    return cases


def source_checks(scratch: Path, dafny: Path):
    sources = [SOURCE, depth_source(scratch), ROOT / "examples/optimization/call_heavy/Main.dfy"]
    output = scratch / "factory_apply.ex"
    run(compile_command(sources, output))
    oracle = scratch / "FactoryOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", *sources])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "factory official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "factory_apply.exs", "values"], data=payload),
                          cases, "factory native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Factory value mismatch for {identity}: {values}")
    return output, len(cases)


def negative_checks(scratch: Path, previous: Path):
    cases = [
        ("unproved", """module FactoryUnproved {
  function Make(a: int): int -> int { (x: int) => a + x }
  function Broken(n: int): int
    ensures Broken(n) == n
  { Make(n)(1) }
}
"""),
        ("unsupported", """module FactoryUnsupported {
  function Make(a: int): int -> set<int> { (x: int) => {a, x} }
  function Use(n: int): set<int> { Make(n)(n + 1) }
}
"""),
    ]
    prior = previous.read_bytes()
    for name, text in cases:
        source = scratch / (name + ".dfy")
        source.write_text(text, encoding="utf-8")
        output = scratch / (name + ".ex")
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(compile_command([source], output), check=False)
            require(result.returncode != 0,
                    f"Factory negative {name} unexpectedly succeeded:\n{result.stdout}{result.stderr}")
            if published:
                require(output.read_bytes() == prior, f"Factory negative {name} changed published output")
            else:
                require(not output.exists(), f"Factory negative {name} published output")
    return len(cases) * 2


def extern_checks(scratch: Path) -> None:
    source = scratch / "FactoryExtern.dfy"
    source.write_text("""module FactoryExtern {
  function {:extern "FactoryApplyNative", "make"} Make(a: int): int -> int {
    (x: int) => a + x
  }
  function Invoke(creator: int -> int, argument: int -> int): int {
    Make(creator(1))(argument(2))
  }
}
""", encoding="utf-8")
    native = scratch / "factory_native.ex"
    native.write_text("""defmodule FactoryApplyNative do
  defp record(tag, value) do
    Process.put(:factory_events, [{tag, value} | Process.get(:factory_events, [])])
    value
  end
  def make(a) do
    record(:native_make, a)
    case Process.get(:factory_native_mode) do
      :raise -> raise ArgumentError, "native-maker-stop"
      :bad -> nil
      _ -> fn x -> record(:native_body, x); a * 100 - x end
    end
  end
end
""", encoding="utf-8")
    output = scratch / "factory_extern.ex"
    denied = run(compile_command([source], output, native=[native]), check=False)
    require(denied.returncode != 0 and not output.exists(),
            "Native factory override must require explicit permission")
    run(compile_command([source], output, native=[native], allow=True))
    run(["elixir", "-r", native, "-r", output, TESTS / "factory_apply.exs", "extern"])


def run_factory_apply(scratch: Path, dafny: Path) -> None:
    """Reuse the built plugin; compile verified fixtures and execute semantic probes."""
    scratch = Path(scratch) / "factory_apply"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    result = run(["elixir", "-r", output, TESTS / "factory_apply.exs"])
    try:
        report = json.loads(result.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed factory native report: {result.stdout!r}") from error
    require(report == {"ordered": 1234, "tape": [["p", 1], ["q", 2], ["r", 3], ["s", 4]],
                       "deferred": [49, 34, 34], "recursive": -514},
            f"Factory native semantic report mismatch: {report!r}")
    failures = negative_checks(scratch, output)
    extern_checks(scratch)
    print(f"Factory application: {comparisons} independent expected/official-Python/native comparisons; "
          f"opaque order/unused/failure/throw/truthiness, escaping/deferred/cursor, "
          f"recursive and bounded-depth behavior; native factory override/opt-in; {failures} negative/publication checks")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-factory-apply-") as directory:
        run_factory_apply(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
