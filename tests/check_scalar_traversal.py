#!/usr/bin/env python3
"""Verified scalar cursors: official values, native effects/errors and reductions.

The imported runner reuses the already-built plugin. Standalone invocation builds
once. Generated code and the arity-boundary source stay in scratch space.
"""
from __future__ import annotations

import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from check_advanced import compile_command, observations, require, run

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
SOURCE = ROOT / "examples/optimization/ScalarKernels.dfy"

ORACLE = """
import importlib
import json
import sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module("_dafny")
modules = {name: importlib.import_module(name) for name in
           ("ScalarKernels", "ScalarClients", "TelemetrySummary", "ScalarArity")}
def decode(value):
    if isinstance(value, list):
        return runtime.Seq([decode(item) for item in value])
    if type(value) not in (int, bool):
        raise TypeError("invalid scalar oracle input")
    return value
for line in sys.stdin:
    request = json.loads(line)
    function = getattr(modules[request["module"]].default__, request["function"])
    result = function(*[decode(arg) for arg in request["args"]])
    if type(result) not in (int, bool):
        raise TypeError("invalid scalar oracle output")
    print(json.dumps({"id": request["id"], "value": result}, separators=(",", ":")))
"""


def right_subtract(xs):
    result = 0
    for x in reversed(xs):
        result = x - result
    return result


def value_cases():
    cases = []

    def add(module, function, args, expected):
        cases.append({"id": f"scalar:{len(cases)}:{module}.{function}",
                      "module": module, "function": function,
                      "args": args, "expected": expected})

    for xs in ([], [7], [10, 3, 2], [4, -2, 7], [-9, -1, 0, 1, 9],
               [-10**100, 10**100, -10**100], list(range(-16, 17))):
        for name in ("Subtract", "LetTail"):
            add("ScalarKernels", name, [xs], right_subtract(xs))
        add("TelemetrySummary", "Sum", [xs], sum(xs))
        if xs:
            add("TelemetrySummary", "Minimum", [xs], min(xs))
            add("TelemetrySummary", "Maximum", [xs], max(xs))
        add("ScalarClients", "LengthValues", [xs],
            right_subtract([x * 2 + len(xs) - i for i, x in enumerate(xs)]))
        add("ScalarClients", "AllPositive", [xs], all(x > 0 for x in xs))
        add("ScalarClients", "AnyNegative", [xs], any(x < 0 for x in xs))
        divided = 0
        for x in reversed(xs):
            divided = (x - divided) // 2
        add("ScalarClients", "DivideValues", [xs], divided)
        for needle in (-2, 0, 10**100):
            add("ScalarKernels", "EqualAll", [xs, needle], all(x == needle for x in xs))
    for xs in ([], [True], [False, True, False, False, True]):
        add("ScalarClients", "Generic", [xs], right_subtract([
            (7 if x else -3) + len(xs) - i for i, x in enumerate(xs)]))
    for name, arity in (("NearLimit", 253), ("OverLimit", 254)):
        args = [[4, -2, 7]] + [0] * (arity - 2) + [5]
        add("ScalarArity", name, args, 18)
    return cases


def arity_source(scratch):
    functions = []
    for name, arity in (("NearLimit", 253), ("OverLimit", 254)):
        names = [f"a{i}" for i in range(arity - 1)]
        formals = ", ".join(["xs: seq<int>"] + [f"{name}: int" for name in names])
        args = ", ".join(["xs[1..]"] + names)
        functions.append(f"  function {name}({formals}): int\n"
                         f"    decreases |xs|\n"
                         f"  {{ if |xs| == 0 then 0 else xs[0] + {names[-1]} - {name}({args}) }}\n")
    source = scratch / "ScalarArity.dfy"
    source.write_text("module ScalarArity {\n" + "\n".join(functions) + "}\n", encoding="utf-8")
    return source


def source_checks(scratch, dafny):
    output = scratch / "scalars.ex"
    sources = [SOURCE, arity_source(scratch)]
    run(compile_command(sources, output))
    oracle = scratch / "ScalarOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", *sources])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "scalar official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "scalar_traversal.exs", "values"], data=payload),
                          cases, "scalar native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value) for value in (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Scalar value mismatch for {identity}: {values}")
    return output, len(cases)


def negative_checks(scratch, previous):
    cases = [
        ("unproved_scalar", """module UnprovedScalar {
  function Sum(xs: seq<int>): int
    ensures Sum(xs) == 0
    decreases |xs|
  { if |xs| == 0 then 0 else xs[0] + Sum(xs[1..]) }
}
""", r"postcondition.*proved|verification.*error"),
        ("unsupported_scalar", """module UnsupportedScalar {
  function Count(xs: seq<set<int>>): int
    decreases |xs|
  { if |xs| == 0 then 0 else 1 + Count(xs[1..]) }
}
""", r"Elixir backend: unsupported runtime type.*set"),
    ]
    prior = previous.read_bytes()
    for name, text, diagnostic in cases:
        source = scratch / (name + ".dfy")
        source.write_text(text, encoding="utf-8")
        output = scratch / (name + ".ex")
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(compile_command([source], output), check=False)
            combined = result.stdout + result.stderr
            require(result.returncode != 0 and re.search(diagnostic, combined, re.I),
                    f"Scalar negative {name} did not fail for its expected reason:\n{combined}")
            if published:
                require(output.read_bytes() == prior, f"Scalar negative {name} changed published output")
            else:
                require(not output.exists(), f"Scalar negative {name} published output")
    return len(cases) * 2


def run_scalar_traversal(scratch: Path, dafny: Path) -> None:
    scratch = Path(scratch) / "scalar-traversal"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    result = run(["elixir", "-r", output, TESTS / "scalar_traversal.exs"])
    try:
        report = json.loads(result.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed scalar native report: {result.stdout!r}") from error
    require(report.get("status") == "scalar-traversal-ok", "Scalar native checks did not complete")
    failures = negative_checks(scratch, output)
    print(f"Scalar traversal: {comparisons} independent expected/official-Python/native comparisons; "
          f"callback/exception/short-circuit/invalid-empty/nonmatching/arity checks; "
          f"{failures} proof/publication checks; median reductions {report['reductions']} "
          f"({report['samples']} fresh processes/size, {report['repetitions']} calls/sample)")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-scalars-") as directory:
        run_scalar_traversal(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
