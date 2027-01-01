#!/usr/bin/env python3
"""Verified structural filters: official/native values, observable order and scaling.

The full Nix gate imports run_filters without rebuilding the plugin. The standalone
entry builds once. All generated/official artifacts remain in temporary storage.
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
from check_sequences import ORACLE as SEQUENCE_ORACLE

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
SOURCE = ROOT / "examples/optimization/FilterKernels.dfy"
ORACLE = SEQUENCE_ORACLE.replace('("SequenceKernels", "SequenceClients")', '("FilterKernels", "FilterClients")')


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": f"filter:{len(cases)}:{function}", "module": "FilterClients",
                      "function": function, "args": args, "expected": expected})

    for xs in ([], [7], [4, -2, 7], [-9, -1, 0, 1, 9],
               [-10**100, 0, 10**100], list(range(-16, 17))):
        n = len(xs)
        for threshold in (-10**101, -2, 0, 10**101):
            kept = [x for x in xs if x >= threshold]
            add("Numbers", [xs, threshold], kept)
            for name in ("Mapped", "Inverted", "GhostMapped"):
                add(name, [xs, threshold], [x * 3 - 2 for x in kept])
        add("Lengths", [xs], [(x + n - i) * 2 for i, x in enumerate(xs) if x + n - i >= 4])
        add("Captures", [xs, -7], [(x + (n - i) * 10 - 7) * 2
                                   for i, x in enumerate(xs) if x + n - i >= 4])
        unequal = []
        i = 0
        while i < n:
            if xs[i] >= 0:
                unequal.append(xs[i] * 3)
                i += 1
            else:
                i += 1 if n - i == 1 else 2
        add("Adjacent", [xs], [
            [x * 3 for i, x in enumerate(xs) if (n - i) % 2 == 1],
            [n - i for i, x in enumerate(xs) if x >= 0],
            [(x - 2 + i) * 3 for i, x in enumerate(xs) if x - 2 + i >= 0],
            [y for x in xs if x >= 0 for y in (x * 3, -x * 3)],
            [x * 3 for x in reversed(xs) if x >= 0],
            [x * 3 for i, x in enumerate(xs) if xs[min(i + 1, n - 1)] >= 0],
            [x * 3 for x in xs if x >= 0],
            [xs[i] * 3 for i in range(0, n - 1, 2) if xs[i] >= 0],
            unequal,
        ])
    for xs in ([], [True], [False, True, False, True]):
        add("Booleans", [xs], [False for x in xs if x])
    for xs in ([], [[]], [[1, -2], [], [-10**100, 0, 10**100]]):
        add("Nested", [xs], [[x for x in ys if x >= 0] for ys in xs if ys])
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "filters.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "FilterOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "filter official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "filter_optimization.exs", "values"], data=payload),
                          cases, "filter native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Filter value mismatch for {identity}: {values}")
    return output, len(cases)


def overflow_checks(scratch: Path):
    # 253 runtime parameters fit the public ABI but not a three-argument helper.
    # Execute the genuine nonmatching function; never inspect its emitted text.
    fillers = [f"a{i}" for i in range(250)]
    declarations = ", ".join(f"{name}: int" for name in fillers)
    unchanged = ", ".join(fillers)
    source = scratch / "FilterOverflow.dfy"
    source.write_text("module FilterOverflow {\n"
                      f"  function Choose(xs: seq<int>, p: int -> bool, f: int -> int, {declarations}): seq<int>\n"
                      "    decreases |xs|\n"
                      "  { if |xs| == 0 then [] else if p(xs[0]) then [f(xs[0])] + "
                      f"Choose(xs[1..], p, f, {unchanged}) else Choose(xs[1..], p, f, {unchanged}) }}\n}}\n",
                      encoding="utf-8")
    output = scratch / "overflow.ex"
    run(compile_command([source], output))
    result = run(["elixir", "-r", output, TESTS / "filter_optimization.exs", "overflow"])
    require(result.stdout.strip() == "filter-overflow-ok", "Filter arity fallback behavior did not complete")


def extern_checks(scratch: Path, previous: Path):
    source = ROOT / "examples/optimization/FilterInterop.dfy"
    adapter = TESTS / "filter_native.ex"
    output = scratch / "filter-interop.ex"
    prior = previous.read_bytes()
    for published in (False, True):
        if published:
            shutil.copyfile(previous, output)
        result = run(compile_command([source], output, native=[adapter]), check=False)
        combined = result.stdout + result.stderr
        require(result.returncode != 0 and re.search(r"extern|trust|audit", combined, re.I),
                f"Filter externs escaped the existing opt-in policy:\n{combined}")
        if published:
            require(output.read_bytes() == prior, "Filter extern rejection changed published output")
        else:
            require(not output.exists(), "Filter extern rejection published output")
    run(compile_command([source], output, native=[adapter], allow=True))
    result = run(["elixir", "-r", adapter, "-r", output, TESTS / "filter_optimization.exs", "extern"])
    require(result.stdout.strip() == "filter-extern-ok", "Filter extern order/error checks did not complete")


def negative_checks(scratch: Path, previous: Path):
    cases = [
        ("unproved_filter", """module UnprovedFilter {
  function Choose(xs: seq<int>): seq<int>
    ensures |Choose(xs)| == 0
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [xs[0]] + Choose(xs[1..]) else Choose(xs[1..]) }
}
""", r"postcondition.*proved|verification.*error"),
        ("unsupported_filter_head", """module UnsupportedFilterHead {
  function Choose(xs: seq<int>): seq<set<int>>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= 0 then [{xs[0]}] + Choose(xs[1..]) else Choose(xs[1..]) }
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
                    f"Filter negative {name} did not fail for its expected reason:\n{combined}")
            if published:
                require(output.read_bytes() == prior, f"Filter negative {name} changed published output")
            else:
                require(not output.exists(), f"Filter negative {name} published output")
    return len(cases) * 2


def run_filters(scratch: Path, dafny: Path) -> None:
    scratch = Path(scratch) / "filters"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    native = run(["elixir", "-r", output, TESTS / "filter_optimization.exs"])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed filter native report: {native.stdout!r}") from error
    require(report.get("status") == "filter-optimization-ok", "Filter native behavior checks did not complete")
    extern_checks(scratch, output)
    overflow_checks(scratch)
    failures = negative_checks(scratch, output)
    print(f"Filters: {comparisons} independent expected/official-Python/native comparisons; "
          f"native predicate/head and explicit extern effects, exceptions, closure captures, tuple/strict/error/nonmatching checks; "
          f"253-argument fallback; {failures} negative/publication and 2 extern opt-in checks; "
          f"fresh-process 128/512 median reductions {report['reductions']}")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-filters-") as directory:
        run_filters(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
