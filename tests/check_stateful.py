#!/usr/bin/env python3
"""State-carrying traversals: verified values, observable effects and reductions.

Standalone builds the plugin once; run_stateful(scratch, dafny) reuses a build.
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
SOURCE = ROOT / "examples/optimization/StatefulKernels.dfy"
ORACLE = SEQUENCE_ORACLE.replace('("SequenceKernels", "SequenceClients")',
                                 '("StatefulKernels", "StatefulClients")')


def state_values(xs, a, b, selecting):
    result = []
    for i, x in enumerate(xs):
        keep = not selecting or x + a >= 0
        if keep:
            result.append((x + a * 100 + b) * 2)
            a, b = a + b + x + len(xs) - i, a - b
        else:
            a, b = a - b - x - len(xs) + i, a + b
    return result


def capture_values(xs, state, n, selecting):
    prior = n
    result = []
    for i, x in enumerate(xs):
        length = len(xs) - i
        if not selecting or x >= 0:
            result.append(state + x + length * 10 + prior)
            prior = state + x + length + n
            state += 1
        else:
            prior = state - x - length + n
            state += 2
    return result


def fallback_values(xs):
    escape = [0] + list(range(len(xs), 1, -1)) if xs else []
    seen, selected = 0, []
    for i, x in enumerate(xs):
        if x >= 0:
            selected.append(seen)
            seen = len(xs) - i
        else:
            seen = len(xs) - i - 1
    skip = [xs[i] + 10 + i // 2 for i in range(0, len(xs), 2)]
    tails, i, state = [], 0, 10
    while i < len(xs):
        if xs[i] >= 0:
            tails.append(xs[i] + state)
            i, state = i + 1, state + 1
        else:
            i, state = i + 2, state - 1
    recursive = [x + (10 if i == 0 else len(xs) - i) for i, x in enumerate(xs)]
    self_filter, state = [], 10
    for i, x in enumerate(xs):
        if x >= 0:
            self_filter.append(x + state)
            state = sum(y >= 0 for y in xs[i + 1:])
        else:
            state -= 1
    return [escape, selected, skip, tails, recursive, self_filter, xs, [x for x in xs if x >= 0]]

def value_cases():
    cases = []

    def add(name, args, expected):
        cases.append({"id": f"stateful:{len(cases)}:{name}", "module": "StatefulClients",
                      "function": name, "args": args, "expected": expected})

    for xs in ([], [7], [4, -2, 7], [-9, -1, 0, 1, 9],
               [-10**100, 0, 10**100], list(range(-8, 9))):
        for a, b in ((10, 2), (-7, 3), (-10**100, 10**101)):
            add("Positions", [xs, a], [x + a + i for i, x in enumerate(xs)])
            add("Mapped", [xs, a, b], [x * 3 - 2 for x in xs])
            add("StatefulMapped", [xs, a, b], state_values(xs, a, b, False))
            for name in ("Selected", "Inverted"):
                add(name, [xs, a, b], state_values(xs, a, b, True))
            add("GhostMapped", [xs, a], [x + a + i for i, x in enumerate(xs)])
            state, selected = a, []
            for x in xs:
                if x >= state:
                    selected.append(state)
                    state += 1
                else:
                    state -= 1
            add("GhostSelected", [xs, a], selected)
            for name, selecting in (("Captures", False), ("FilterCaptures", True)):
                add(name, [xs, a, -13], capture_values(xs, a, -13, selecting))
            for threshold in (-10**101, 0, 10**101):
                add("Eligible", [xs, threshold, a], [a + i for i, x in enumerate(xs) if x >= threshold])
        add("Fallback", [xs], fallback_values(xs))
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "stateful.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "StatefulOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "stateful official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "stateful_traversal.exs", "values"], data=payload),
                          cases, "stateful native Elixir")
    for case in cases:
        identity = case["id"]
        values = [json.dumps(value, sort_keys=True) for value in (case["expected"], official[identity], native[identity])]
        require(values[0] == values[1] == values[2], f"Stateful value mismatch for {identity}: {values}")
    return output, len(cases)


def arity_checks(scratch: Path):
    declarations = []
    for selecting in (False, True):
        for arity in (252, 253):
            base = 5 if selecting else 4
            fillers = [f"a{i}" for i in range(arity - base)]
            name = ("Filter" if selecting else "Map") + str(arity)
            parameters = ["xs: seq<int>", "ghost proofWitness: int", "state: int"]
            if selecting:
                parameters.append("p: int -> bool")
            parameters += ["head: int -> int", "update: int -> int"]
            parameters += [f"{item}: int" for item in fillers]
            arguments = ["xs[1..]", "proofWitness + 1", "update(state + 1)"]
            if selecting:
                arguments.append("p")
            arguments += ["head", "update"] + fillers
            recursive = f"{name}({', '.join(arguments)})"
            body = f"[head(xs[0] + state)] + {recursive}"
            if selecting:
                body = f"if p(xs[0]) then {body} else {recursive}"
            declarations.append(f"  function {name}({', '.join(parameters)}): seq<int>\n"
                                f"    decreases |xs|\n  {{ if |xs| == 0 then [] else {body} }}\n")
    source = scratch / "StatefulArity.dfy"
    source.write_text("module StatefulArity {\n" + "\n".join(declarations) + "}\n", encoding="utf-8")
    output = scratch / "arity.ex"
    run(compile_command([source], output))
    run(["elixir", "-r", output, TESTS / "stateful_traversal.exs", "arity"])


def negative_checks(scratch: Path, previous: Path):
    cases = [
        ("unproved", """module StatefulUnproved {
  function Map(xs: seq<int>, state: int): seq<int>
    ensures |Map(xs, state)| == 0
    decreases |xs|
  { if |xs| == 0 then [] else [state] + Map(xs[1..], state + 1) }
}
"""),
        ("unsupported", """module StatefulUnsupported {
  function Select(xs: seq<int>, state: int): seq<set<int>>
    decreases |xs|
  { if |xs| == 0 then [] else if xs[0] >= state then [{state}] + Select(xs[1..], state + 1)
    else Select(xs[1..], state - 1) }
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
            combined = result.stdout + result.stderr
            require(result.returncode != 0,
                    f"Stateful negative {name} unexpectedly succeeded:\n{combined}")
            if published:
                require(output.read_bytes() == prior, f"Stateful negative {name} changed published output")
            else:
                require(not output.exists(), f"Stateful negative {name} published output")
    return len(cases) * 2


def run_stateful(scratch: Path, dafny: Path) -> None:
    scratch = Path(scratch) / "stateful"
    scratch.mkdir(parents=True)
    output, comparisons = source_checks(scratch, Path(dafny))
    native = run(["elixir", "-r", output, TESTS / "stateful_traversal.exs"])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed stateful native report: {native.stdout!r}") from error
    failures = negative_checks(scratch, output)
    arity_checks(scratch)
    print(f"Stateful: {comparisons} independent expected/official-Python/native comparisons; "
          f"native branch/order/state/capture/failure and ordinary fallback checks; "
          f"252/253-argument boundaries; {failures} negative/publication checks; "
          f"fresh-process reductions {report['reductions']}")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-stateful-") as directory:
        run_stateful(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
