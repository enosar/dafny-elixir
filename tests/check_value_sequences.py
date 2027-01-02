#!/usr/bin/env python3
"""Sequence construction, prefixes and partition slices across real backends."""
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
SOURCE = ROOT / "examples/values/Sequences.dfy"
NATIVE = ROOT / "tests/value_sequences.exs"
ORACLE = SEQUENCE_ORACLE.replace('("SequenceKernels", "SequenceClients")', '("ValueSequences",)')


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": f"value-sequences:{len(cases)}:{function}", "module": "ValueSequences",
                      "function": function, "args": args, "expected": expected})

    for size in (0, 1, 2, 7, 32, 128):
        for bias in (-10**100, -7, 0, 10**100):
            add("Build", [size, bias], [index * index + bias for index in range(size)])
    for size in (0, 1, 2, 7, 16):
        add("Nested", [size], [[i + j for j in range(i)] for i in range(size)])
    sequences = ([], [1], [1, 2], [2, 1], [-10**100, 0, 7])
    for left in sequences:
        for right in sequences:
            is_prefix = len(left) <= len(right) and left == right[:len(left)]
            add("Prefix", [left, right], is_prefix)
            add("ProperPrefix", [left, right], is_prefix and len(left) < len(right))
    for xs in ([], [1], [4, -2, 7], list(range(10))):
        for count in range(len(xs) + 1):
            add("Split", [xs, count], [xs[:count], xs[count:]])
    for xs in ([], [-9], [0], [7, -3, 0, 10**100], list(range(-8, 9))):
        add("HeadFacts", [xs], [True for _ in xs])
        add("CountHeadSizes", [xs], len(xs))
    return cases


def run_value_sequences(scratch: Path, dafny: Path) -> None:
    scratch = Path(scratch) / "value_sequences"
    scratch.mkdir(parents=True)
    output = scratch / "sequences.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "SequenceOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "complete sequence official Python")
    native = observations(run(["elixir", "-r", output, NATIVE, "values"], data=payload),
                          cases, "complete sequence native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in
                  (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Complete sequence mismatch {identity}: {values}")
    native_effects = json.loads(run(["elixir", "-r", output, NATIVE]).stdout)
    require(native_effects == {"constructed": [0, 3, 6, 9], "captured": [107, 108, 109, 110, 111],
                               "strict_prefix": False, "filtered_heads": 3},
            f"Sequence effect/capture observations differ: {native_effects}")
    negatives = [
        ("negative_length", "function Bad(n: int): seq<int> { seq(n, i => i) }", "proof"),
        ("oversized_partition", "function Bad(xs: seq<int>): seq<seq<int>> { xs[|xs| + 1:] }", "proof"),
        ("heap_initializer", "function Bad(n: nat, a: array<int>): seq<array<int>> { seq(n, i => a) }", "unsupported"),
    ]
    previous = output.read_bytes()
    for name, body, category in negatives:
        source = scratch / (name + ".dfy")
        source.write_text("module Negative { " + body + " }\n", encoding="utf-8")
        target = scratch / (name + ".ex")
        for published in (False, True):
            if published:
                shutil.copyfile(output, target)
            result = run(compile_command([source], target), check=False)
            diagnostic = result.stdout + result.stderr
            require(result.returncode != 0, f"Sequence negative {name} succeeded")
            if category == "proof":
                require(re.search(r"Dafny program verifier finished with \d+ verified, [1-9]\d* errors?", diagnostic),
                        f"Sequence negative {name} did not reach proof checking: {diagnostic}")
            else:
                require("Elixir backend: unsupported" in diagnostic,
                        f"Sequence heap negative did not reach backend checking: {diagnostic}")
            require(target.read_bytes() == previous if published else not target.exists(),
                    f"Sequence negative {name} changed publication")
    print(f"Value sequences: {len(cases)} independent/official/native comparisons; constructor/factory "
          "order, errors/throws, captures, strict prefixes and recursive set heads; 6 publication negatives")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-value-sequences-") as directory:
        run_value_sequences(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
