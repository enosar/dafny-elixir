#!/usr/bin/env python3
"""Finite comprehension/quantifier differential values, effects and fail-closed publication."""
from __future__ import annotations

import json
from pathlib import Path
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True

from check_advanced import compile_command, observations, require, run

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
SOURCE = ROOT / "examples/values/Bounds.dfy"

ORACLE = """
import importlib
import json
import sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module("_dafny")
module = importlib.import_module("ValueBounds")
def encode(value):
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    if type(value) not in (int, bool):
        raise TypeError("invalid bounded oracle output")
    return value
for line in sys.stdin:
    request = json.loads(line)
    function = getattr(module.default__, request["function"])
    result = function(*request["args"])
    print(json.dumps({"id": request["id"], "value": encode(result)}, separators=(",", ":")))
"""


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": f"{function}:{len(cases)}", "module": "ValueBounds",
                      "function": function, "args": args, "expected": expected})

    for lo, hi in [(-7, 8), (0, 0), (4, -2), (1, 2), (2, 3),
                   (10**80, 10**80 + 7), (-10**80, -10**80 + 5)]:
        domain = range(lo, hi)
        add("Range", [lo, hi], [len({i % 3 for i in domain if i % 2 == 0}),
                               max(hi - lo, 0), 1,
                               int(any(i % 2 == 0 for i in domain))])
    add("Generic", [], [3, 2, 3, 2])
    for n in (0, 1, 2, 3, 7):
        add("Dependent", [n], [n * (n - 1) // 2, n, max(n - 1, 0)])
    for n in (-10**80, -3, 0, 14, 10**80):
        add("Shadow", [n], [1, 1])
    add("Collisions", [], [True, True, True])
    add("Typed", [], [2, 3, 4, 3, 8, 1, 4])
    add("Domains", [], [True] * 6)
    add("InfiniteResult", [], [True, True])
    add("Characters", [], [True, False, True])
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "bounds.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "BoundsOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "bounded official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "value_bounds.exs", "values"], data=payload),
                          cases, "bounded native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in
                  (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Bounded value mismatch for {identity}: {values}")
    require(run(["elixir", "-r", output, TESTS / "value_bounds.exs"]).stdout.strip() == "value-bounds-ok",
            "Native bounded-domain, short-circuit, callback, throw and capture checks did not complete")
    return output, len(cases)


def negative_checks(scratch: Path, previous: Path):
    directory = scratch / "negative"
    directory.mkdir()
    cases = [
        ("nonfunctional_map", """module BadBounds {
  function F(): map<int, int> { map i | 0 <= i < 2 :: 0 := i }
}""", r"same key|same value|equal|functional|verification.*error"),
        ("unbounded_quantifier", """module BadBounds {
  function F(): bool { forall i: int :: i == i }
}""", r"bound|compilable|enumerat"),
        ("unbounded_iset", """module BadBounds {
  function F(): iset<int> { iset i: int :: i }
}""", r"bound|compilable|enumerat"),
        ("unbounded_imap", """module BadBounds {
  function F(): imap<int, int> { imap i: int :: i }
}""", r"bound|compilable|enumerat"),
        ("infinite_typed_domain", """module BadBounds {
  function F(xs: iset<int>): set<int> { set i | i in xs :: i }
}""", r"finite|bound|compilable|enumerat"),
        ("such_that", """module BadBounds {
  function F(): int { var x :| 0 <= x < 2; x }
}""", r"determin|such.that|nondetermin"),
        ("binding_guard", """module BadBounds {
  function F(): int { if x :| 0 <= x < 2 then x else 0 }
}""", r"determin|binding|nondetermin"),
        ("failed_postcondition", """module BadBounds {
  function F(): set<int> ensures false { set i | 0 <= i < 3 :: i }
}""", r"postcondition.*proved|verification.*error"),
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
                    f"Bounded negative {name} did not fail for its expected reason:\n{combined}")
            if published:
                require(output.read_bytes() == prior, f"Bounded failure {name} changed the published library")
            else:
                require(not output.exists(), f"Bounded failure {name} published a new library")
    return len(cases) * 2


def run_value_bounds(scratch: Path, dafny: Path) -> None:
    """Exercise the already-built backend; no backend build is performed here."""
    scratch = Path(scratch) / "value-bounds"
    scratch.mkdir(parents=True)
    previous, count = source_checks(scratch, Path(dafny))
    negatives = negative_checks(scratch, previous)
    print(f"Value bounds: {count} independent official-Python/native values; "
          f"native finite domains, short circuits, callbacks, throws and closures; {negatives} publication negatives")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-value-bounds-") as directory:
        run_value_bounds(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        raise SystemExit(str(error))
