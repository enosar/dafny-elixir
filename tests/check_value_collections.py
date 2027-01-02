#!/usr/bin/env python3
"""Value collection source/official/native comparisons and checked ABI boundaries."""
from __future__ import annotations

from collections import Counter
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
SOURCE = ROOT / "examples/values/Collections.dfy"
ORACLE = """
import importlib, json, sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module('_dafny')
module = importlib.import_module('ValueCollections')
def encode(value):
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    if type(value) not in (int, bool):
        raise TypeError('invalid collection observation')
    return value
for line in sys.stdin:
    request = json.loads(line)
    value = getattr(module.default__, request['function'])(*request['args'])
    print(json.dumps({'id': request['id'], 'value': encode(value)}, separators=(',', ':')))
"""


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": f"collections:{len(cases)}:{function}", "module": "ValueCollections",
                      "function": function, "args": args, "expected": expected})

    def subset(left, right):
        return all(count <= right[key] for key, count in left.items())

    triples = [(0, 0, 0), (1, 2, 3), (1, 1, 2), (1, 2, 1), (2, 1, 1),
               (-7, 0, 7), (0, -1, 0), (-10**100, 0, 10**100)]
    for a, b, c in triples:
        s, t = {a, b}, {b, c}
        add("Sets", [a, b, c], [a in s, c not in s, s == {b, a}, s != t,
            s <= t, s < t, s >= t, s > t, s.isdisjoint(t), s | t == {a, b, c},
            s & t == t & s, s - t == {a} - {b, c}, True, bool(s), True, True])
        add("SetSizes", [a, b, c], [len(s), len(t), len(s | t), len(s & t), len(s - t), 0])
        ms, mt = Counter([a, b, a]), Counter([b, c])
        add("MultiRelations", [a, b, c], [a in ms, c not in ms, True, ms != mt,
            subset(ms, mt), ms != mt and subset(ms, mt), subset(mt, ms),
            ms != mt and subset(mt, ms), not (ms.keys() & mt.keys()), True, True, True, True])
        for n in (0, 1, 4, 10**60):
            updated = ms.copy()
            updated[c] = n
            add("Multis", [a, b, c, n], [3, 2, ms[a], ms[c], (ms + mt)[a],
                (ms & mt)[a], (ms - mt)[a], sum((ms - mt).values()), n,
                sum(updated.values()), sum(updated.values()) - n, ms[a], 1, 0, 0, 0])
    for a, b in [(0, 0), (0, 1), (1, 0), (-3, 3), (7, 7), (-10**100, 10**100)]:
        m = dict([(a, 10), (b, 20), (a, 30)])
        add("Maps", [a, b], [30, 99, 30, 77, len(m), len(m), len(m), len(set(m.values())),
                             len(m), len(m.keys() - {a}), 0])
        add("MapRelations", [a, b], [True, True, a + b not in m, True, True, True, True, True, True, True])
        add("FiniteInfinite", [a, b], [True] * 12)
    for x in (-10**100, -7, 0, 1, 10**100):
        add("Nested", [x], [True] * 10)
        add("FunctionMaps", [x], [x + 7, 14, x + 7, x + 7, 14, 2, 2])
    add("RealKeys", [], [True] * 6)
    return cases


def negative_checks(scratch: Path, previous: Path):
    directory = scratch / "negative"
    directory.mkdir()
    proof_failure = r"Dafny program verifier finished with \d+ verified, [1-9]\d* errors?"
    cases = [
        ("missing_map_key", "function F(): int { map[1 := 2][3] }", proof_failure),
        ("unchecked_map_key", "function F(m: map<int,int>, k: int): int { m[k] }", proof_failure),
        ("negative_multiplicity", "function F(): multiset<int> { multiset{1}[1 := -1] }", proof_failure),
        ("false_collection_proof", "function F(): int ensures {1} == {2} { 0 }", proof_failure),
        ("function_keys", "function F(f: int -> int): bool { f in {f} }", r"equality|support|error"),
        ("array_values", "function F(a: array<int>): set<array<int>> { {a} }", r"unsupported|runtime type|array"),
        ("lazy_values", "codatatype S = More(n: int, tail: S) function F(s: S): set<S> { {s} }", r"unsupported|coinductive|codatatype|equality|runtime type"),
    ]
    prior = previous.read_bytes()
    for name, declaration, diagnostic in cases:
        source = directory / f"{name}.dfy"
        source.write_text("module BadCollections { " + declaration + " }\n", encoding="utf-8")
        output = directory / f"{name}.ex"
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(compile_command([source], output), check=False)
            require(result.returncode != 0 and re.search(diagnostic, result.stdout + result.stderr, re.I),
                    f"Collection negative {name} failed for the wrong reason:\n{result.stdout}{result.stderr}")
            if published:
                require(output.read_bytes() == prior, f"Collection failure {name} replaced published output")
                report = json.loads(run(["elixir", "-r", output, TESTS / "value_collections.exs"]).stdout)
                require(report["original_map_value"] == 30, f"Published collection output stopped executing after {name}")
            else:
                require(not output.exists(), f"Collection failure {name} published output")
    return len(cases) * 2


def run_value_collections(scratch: Path, dafny: Path) -> None:
    """Use an already-built backend; compile/prove before native/official execution."""
    scratch = Path(scratch) / "value-collections"
    scratch.mkdir(parents=True)
    output = scratch / "collections.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "CollectionOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "collections official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "value_collections.exs", "values"], data=payload),
                          cases, "collections native Elixir")
    for case in cases:
        identity = case["id"]
        require(case["expected"] == official[identity] == native[identity],
                f"Collection mismatch for {identity}: expected {case['expected']}, "
                f"official {official[identity]}, native {native[identity]}")
    report = json.loads(run(["elixir", "-r", output, TESTS / "value_collections.exs"]).stdout)
    require(report == {"invalid_domains": 44, "set_size": 2, "multiset_size": 3,
                       "original_map_value": 30, "tuple_items": True, "callback_calls": 1},
            f"Native collection ABI observations differ: {report}")
    failures = negative_checks(scratch, output)
    print(f"Collections: {len(cases)} independent/official/native comparisons; "
          f"{report['invalid_domains']} native invalid-domain cases; callbacks, persistence and tagged Items; "
          f"{failures} negative/publication checks")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-value-collections-") as directory:
        run_value_collections(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
