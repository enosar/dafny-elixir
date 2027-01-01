#!/usr/bin/env python3
"""Verified sequence kernels: independent values, native effects, reductions scaling.

run_sequences uses an already-built plugin. The standalone entry builds once;
all generated libraries and official-backend outputs remain in scratch space.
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
SOURCE = ROOT / "examples/optimization/SequenceKernels.dfy"

# Adapter only: execution is the official generated backend, with recursive
# conversion at the JSON/sequence boundary (including nested sequences).
ORACLE = """
import importlib
import json
import sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module("_dafny")
modules = {name: importlib.import_module(name) for name in ("SequenceKernels", "SequenceClients")}
def decode(value):
    if isinstance(value, list):
        return runtime.Seq([decode(item) for item in value])
    if type(value) not in (int, bool):
        raise TypeError("invalid sequence oracle input")
    return value
def encode(value):
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    if type(value) not in (int, bool):
        raise TypeError("invalid sequence oracle output")
    return value
for line in sys.stdin:
    request = json.loads(line)
    function = getattr(modules[request["module"]].default__, request["function"])
    result = function(*[decode(arg) for arg in request["args"]])
    print(json.dumps({"id": request["id"], "value": encode(result)}, separators=(",", ":")))
"""


def value_cases():
    cases = []

    def add(module, function, args, expected):
        cases.append({"id": f"sequence:{len(cases)}:{module}.{function}",
                      "module": module, "function": function,
                      "args": args, "expected": expected})

    for xs in ([], [7], [4, -2, 7], [-9, -1, 0, 1, 9],
               [-10**100, 0, 10**100], list(range(-16, 17))):
        n = len(xs)
        for offset in (-17, 0, 10**80):
            add("SequenceClients", "Numbers", [xs, offset], [x * 3 + offset for x in xs])
        add("SequenceClients", "GhostNumbers", [xs], [x - 7 for x in xs])
        add("SequenceClients", "LengthValues", [xs], [x * 2 + (n - i) * 10 for i, x in enumerate(xs)])
        add("SequenceClients", "ClosureValues", [xs, -2, 7],
            [x + (n - i) * 10 - 193 for i, x in enumerate(xs)])
        add("SequenceKernels", "Commuted", [xs], [x * 2 for x in xs])
        add("SequenceKernels", "QualifiedMap", [xs], [x + 17 for x in xs])
        for needle in (-2, 0, 10**100):
            expected = [x == needle for x in xs]
            add("SequenceKernels", "StrictEquals", [xs, needle], expected)
            add("SequenceKernels", "StrictContains", [xs, needle], expected)
        add("SequenceClients", "Adjacent", [xs], [
            list(range(n, 0, -1)),
            [(x - 2 + i) * 3 for i, x in enumerate(xs)],
            [x * 3 for x in reversed(xs)],
            [y for x in xs for y in (x * 3, -x * 3)],
            [xs[min(i + 1, n - 1)] * 3 for i in range(n)],
            list(range(n - 1, -1, -1)),
            [x * 3 for x in xs],
            [xs[i] * 3 for i in range(0, n - 1, 2)],
        ])

    for xs in ([], [True], [False, True, False, False, True]):
        add("SequenceClients", "Booleans", [xs], [not x for x in xs])
    for xs in ([], [[]], [[1, -2], [], [10**100, -10**100]]):
        add("SequenceClients", "Nested", [xs], [[x * 2 - 1 for x in ys] for ys in xs])
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "sequences.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "SequenceOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])

    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"],
                                data=payload), cases, "sequence official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "sequence_optimization.exs", "values"],
                              data=payload), cases, "sequence native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Sequence value mismatch for {identity}: {values}")
    return output, len(cases)


def negative_checks(scratch: Path, previous: Path):
    directory = scratch / "negative"
    directory.mkdir()
    cases = [
        ("unproved_map", """module UnprovedMap {
  function Map(xs: seq<int>): seq<int>
    ensures |Map(xs)| == 0
    decreases |xs|
  { if |xs| == 0 then [] else [xs[0]] + Map(xs[1..]) }
}
""", r"postcondition.*proved|verification.*error"),
        ("unsupported_map_head", """module UnsupportedMapHead {
  function Map(xs: seq<int>): seq<set<int>>
    decreases |xs|
  { if |xs| == 0 then [] else [{xs[0]}] + Map(xs[1..]) }
}
""", r"Elixir backend: unsupported runtime type.*set"),
    ]
    prior = previous.read_bytes()
    for name, text, diagnostic in cases:
        source = directory / (name + ".dfy")
        source.write_text(text, encoding="utf-8")
        output = directory / (name + ".ex")
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(compile_command([source], output), check=False)
            combined = result.stdout + result.stderr
            require(result.returncode != 0 and re.search(diagnostic, combined, re.I),
                    f"Sequence negative {name} did not fail for its expected reason:\n{combined}")
            if published:
                require(output.read_bytes() == prior, f"Sequence negative {name} changed published output")
            else:
                require(not output.exists(), f"Sequence negative {name} published output")
    return len(cases) * 2


def run_sequences(scratch: Path, dafny: Path) -> None:
    """Prove/compile using the existing plugin, then execute actual native kernels."""
    scratch = Path(scratch) / "sequences"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    native = run(["elixir", "-r", output, TESTS / "sequence_optimization.exs"])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed sequence native report: {native.stdout!r}") from error
    require(report.get("status") == "sequence-optimization-ok", "Sequence native behavior checks did not complete")
    failures = negative_checks(scratch, output)
    print(f"Sequences: {comparisons} independent expected/official-Python/native comparisons; "
          f"native callback order, exceptions, closure capture, empty/strict/tuple ABI checks; "
          f"{failures} negative/publication checks; median reductions "
          f"128={report['small_reductions']}, 512={report['large_reductions']} "
          f"({report['samples']} fresh processes/size, {report['repetitions']} calls/sample)")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-sequences-") as directory:
        run_sequences(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
