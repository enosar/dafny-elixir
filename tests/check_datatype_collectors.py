#!/usr/bin/env python3
"""Verified ADT collectors: independent values, native effects, ABI and reductions.

The imported runner reuses the built plugin; the standalone entry builds once.
"""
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
SOURCE = ROOT / "examples/optimization/DatatypeCollectors.dfy"
ORACLE = SEQUENCE_ORACLE.replace('("SequenceKernels", "SequenceClients")',
                                 '("DatatypeCollectors", "DatatypeCollectorClients")')


def numeric_values(xs, a, b):
    values = []
    for i, x in enumerate(xs):
        if (len(xs) - i) % 2:
            values.append(x * 100 + a * 10 + b)
            a, b = a + b, a - b
        else:
            values.append(x * 100 + b * 10 + a)
            a, b = a - b, a + b
    return values


def generic_values(xs):
    a = b = 0
    values = []
    for i, x in enumerate(xs):
        values.append(x + [a + b])
        if (len(xs) - i) % 2:
            a, b = a + b + 1, a - b - 1
        else:
            a, b = a - b + 1, a + b - 1
    return values


def capture_values(xs, state, n):
    values = []
    prior = n
    for x in xs:
        values.append(state + x + prior)
        prior = state + x + n
        state += 1
    return values


def fallback_values(xs):
    # Separate emits the suffix twice, in source order, after its own head.
    repeated = []
    for x in reversed(xs):
        repeated = [x * 2] + repeated + repeated
    return [[y * 2 for x in xs for y in (x, -x)],
            [x * 2 for x in reversed(xs)], [x * 2 for x in xs], repeated,
            [(x + len(xs) - i - 1) * 2 for i, x in enumerate(xs)]]


def value_cases():
    cases = []

    def add(name, args, expected):
        cases.append({"id": f"datatype-collector:{len(cases)}:{name}",
                      "module": "DatatypeCollectorClients", "function": name,
                      "args": args, "expected": expected})

    for xs in ([], [7], [4, -2], [4, -2, 7], [-9, -1, 0, 1, 9],
               [-10**100, 0, 10**100], list(range(-8, 9))):
        add("Values", [xs], xs)
        for a, b in ((10, 2), (-7, 3), (-10**100, 10**101)):
            add("Numbers", [xs, a, b], numeric_values(xs, a, b))
            for n in (-13, 10**100):
                add("Captures", [xs, a, n], capture_values(xs, a, n))
        if len(xs) <= 5:
            add("Fallback", [xs], fallback_values(xs))
    for xs in ([], [[]], [[1, -2], [], [10**100, -10**100]], [[1], [2], [3], [4]]):
        add("Generic", [xs], generic_values(xs))
    for xs in ([], [True], [False, True, False, True]):
        add("Booleans", [xs], xs)
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "datatype_collectors.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "DatatypeCollectorOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "datatype collector official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "datatype_collectors.exs", "values"], data=payload),
                          cases, "datatype collector native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in
                  (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Datatype collector mismatch for {identity}: {values}")
    return output, len(cases)


def arity_checks(scratch: Path):
    declarations = []
    for arity in (254, 255):
        fillers = [f"a{i}" for i in range(arity - 4)]
        parameters = ["node: Chain", "ghost proofWitness: int", "state: int",
                      "head: int -> int", "update: int -> int"] + [f"{name}: int" for name in fillers]
        arguments = ["next", "proofWitness + evidence", "update(state + 1)", "head", "update"] + fillers
        declarations.append(
            f"  function Collect{arity}({', '.join(parameters)}): seq<int>\n"
            "    decreases node\n  {\n    match node\n    case End(p) => []\n"
            f"    case Link(value, evidence, next) => [head(value + state + {fillers[0]} + {fillers[-1]})] + "
            f"Collect{arity}({', '.join(arguments)})\n  }}\n")
    source = scratch / "DatatypeCollectorArity.dfy"
    source.write_text("module DatatypeCollectorArity {\n"
                      "  datatype Chain = End(ghost proofWitness: int) | Link(value: int, ghost evidence: int, next: Chain)\n"
                      + "\n".join(declarations) + "}\n", encoding="utf-8")
    output = scratch / "arity.ex"
    run(compile_command([source], output))
    run(["elixir", "-r", output, TESTS / "datatype_collectors.exs", "arity"])


def negative_checks(scratch: Path, previous: Path):
    cases = [
        ("unproved", """module DatatypeCollectorUnproved {
  datatype Chain = End | Link(value: int, next: Chain)
  function Collect(node: Chain): seq<int>
    ensures |Collect(node)| == 0
    decreases node
  { match node case End => [] case Link(value, next) => [value] + Collect(next) }
}
"""),
        ("unsupported", """module DatatypeCollectorUnsupported {
  datatype Chain = End | Link(value: int, next: Chain)
  function Collect(node: Chain): seq<set<int>>
    decreases node
  { match node case End => [] case Link(value, next) => [{value}] + Collect(next) }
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
                    f"Datatype collector negative {name} succeeded:\n{result.stdout}{result.stderr}")
            if published:
                require(output.read_bytes() == prior, f"Datatype collector negative {name} changed published output")
            else:
                require(not output.exists(), f"Datatype collector negative {name} published output")
    return len(cases) * 2


def run_datatype_collectors(scratch: Path, dafny: Path) -> None:
    scratch = Path(scratch) / "datatype_collectors"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    native = run(["elixir", "-r", output, TESTS / "datatype_collectors.exs"])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed datatype collector native report: {native.stdout!r}") from error
    arity_checks(scratch)
    failures = negative_checks(scratch, output)
    print(f"Datatype collectors: {comparisons} independent expected/official-Python/native comparisons; "
          f"native tag/branch/order/state/capture/error/fallback checks; 254/255-argument boundaries; "
          f"{failures} negative/publication checks; fresh-process reductions {report['reductions']}")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-datatype-collectors-") as directory:
        run_datatype_collectors(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
