#!/usr/bin/env python3
"""Verified named value types and erased tuples, with official/native value oracles."""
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
SOURCE = ROOT / "examples/values/NamedTypes.dfy"

ORACLE = """
import importlib
import json
import sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module('_dafny')
client = importlib.import_module('NamedTypeClients').default__
def encode(value):
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    if type(value) not in (int, bool):
        raise TypeError('unexpected named-type observation: ' + repr(value))
    return value
for line in sys.stdin:
    request = json.loads(line)
    value = getattr(client, request['function'])(*request['args'])
    print(json.dumps({'id': request['id'], 'value': encode(value)}, separators=(',', ':')))
"""


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": function + ":" + repr(args), "function": function,
                      "args": args, "expected": expected})

    for n in (-10**80, -129, -1, 0, 1, 127, 10**80):
        add("Aliases", [n], [n + 3, n, 2 * n + 2, abs(n) + 1, 1, n + 7])
        add("Nested", [n], [n, 2 * n + 2])
        add("Numeric", [n], [n, n, n])
        add("Tuples", [n], [n, int(n >= 0), 1, n + 3, 1, 1, n + 5, 1, n, n + 20])
        add("GhostDestructure", [n], [n, int(n >= 0), n])
    for n in (-128, -127, -1, 0, 1, 126, 127):
        add("Native", [n], [n + 128, n] * 4)
    add("NativePreferences", [], [31, 30, 29])
    add("NativeExtremes", [], [255, -128, 65535, -32768, 4294967295, -2147483648,
                                18446744073709551615, -9223372036854775808])
    return cases


def source_checks(scratch: Path, dafny: Path):
    output = scratch / "value-types.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "ValueTypesOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "named types official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "value_types.exs", "values"], data=payload),
                          cases, "named types native Elixir")
    for case in cases:
        identity = case["id"]
        require(case["expected"] == official[identity] == native[identity],
                f"Named-type value mismatch for {identity}: expected {case['expected']!r}, "
                f"official {official[identity]!r}, native {native[identity]!r}")
    abi = run(["elixir", "-r", output, TESTS / "value_types.exs", "abi"])
    require(abi.stdout.strip() == "value-types-abi-ok", "Named-type native ABI observations failed")
    return output, len(cases)


def native_catalog_checks(scratch: Path):
    # The Python backend intentionally lacks the 128-bit/JS-number native names;
    # exercise those advertised Elixir choices through a native-only source client.
    source = scratch / "NativeTypeCatalog.dfy"
    source.write_text("""module NativeTypeCatalog {
  newtype {:nativeType "number"} Number = x: int | -9007199254740991 <= x < 9007199254740992 witness 0
  newtype {:nativeType "udoublelong"} U128 = x: int | 0 <= x < 340282366920938463463374607431768211456 witness 0
  newtype {:nativeType "doublelong"} I128 = x: int | -170141183460469231731687303715884105728 <= x < 170141183460469231731687303715884105728 witness 0
  function Bounds(): seq<int> {
    [(-9007199254740991 as Number) as int, (9007199254740991 as Number) as int,
     (340282366920938463463374607431768211455 as U128) as int,
     (-170141183460469231731687303715884105728 as I128) as int,
     (170141183460469231731687303715884105727 as I128) as int]
  }
}
""", encoding="utf-8")
    output = scratch / "native-type-catalog.ex"
    run(compile_command([source], output))
    native = run(["elixir", "-r", output, TESTS / "value_types.exs", "catalog"])
    require(native.stdout.strip() == "value-types-catalog-ok", "Extended native-type catalog values failed")

def negative_checks(scratch: Path, previous: Path):
    directory = scratch / "value-types-negative"
    directory.mkdir()
    proof_error = r"Dafny program verifier finished with \d+ verified, [1-9]\d* errors?"
    cases = [
        ("false_subset_witness", "type Bad = x: int | 0 < x witness 0", proof_error),

        ("false_arrow_witness", "type Bad = f: (int -> int) | f(0) == 1 witness (x: int) => x", proof_error),
        ("false_generic_witness", "type Bad<T> = xs: seq<T> | 0 < |xs| witness []", proof_error),
        ("false_newtype_witness", "newtype Bad = x: int | 0 < x witness 0", proof_error),
        ("false_ghost_witness", "type Bad = x: int | 0 < x ghost witness 0", proof_error),
        ("false_default_witness", "type Bad = x: int | 0 < x", proof_error),
        ("out_of_range_cast", 'newtype {:nativeType "byte"} B = x: int | 0 <= x < 256 witness 0\n'
         'function F(): B { 256 as B }', proof_error),
        ("subset_constraint", "type P = x: int | 0 < x witness 1\nfunction F(): P { 0 }", proof_error),
        ("fractional_cast", "function F(): int { 0.5 as int }", proof_error),
        ("native_range", 'newtype {:nativeType "byte"} B = x: int | 0 <= x < 65536 witness 0',
         r"native|compatible|heuristic|range"),
        ("native_unknown", 'newtype {:nativeType "not-a-native-type"} B = int', r"nativeType|not known"),
        ("native_malformed", 'newtype {:nativeType false, true} B = int', r"nativeType"),
        ("native_duplicate", 'newtype {:nativeType false} {:nativeType false} B = int', r"nativeType|duplicate"),
        ("native_on_alias", 'type {:nativeType false} B = int', r"nativeType|attribute"),
        ("newtype_attribute", 'newtype {:notErased} B = int', r"unsupported.*attribute"),
        ("alias_attribute", 'type {:notErased} B = int', r"unsupported.*attribute"),
        ("newtype_runtime_function", 'newtype B = int { function F(): int { 0 } }',
         r"unsupported.*runtime|only top-level pure functions"),
        ("newtype_runtime_method", 'newtype B = int { method M() {} }',
         r"unsupported.*runtime|only top-level pure functions"),
        ("heap_alias", "type A = array<int>", r"unsupported.*runtime type|unsupported.*declaration"),
        ("heap_trait", "trait T {}", r"unsupported.*declaration"),
        ("lazy_alias", "codatatype Stream = S(head: int, tail: Stream)\ntype A = Stream",
         r"unsupported.*declaration|unsupported.*runtime type"),
        ("iterator", "iterator I() yields (x: int) { yield 0; }", r"unsupported.*declaration|iterators.*forbidden|determinism"),
        ("opaque", "type O", r"unsupported.*declaration"),
        ("cyclic_alias", "type A = B\ntype B = A", r"cycle|cyclic|recursive"),
        ("nested_cyclic_alias", "type A = seq<A>", r"cycle|cyclic|recursive"),
    ]
    prior = previous.read_bytes()
    for name, declarations, diagnostic in cases:
        source = directory / (name + ".dfy")
        source.write_text("module Bad {\n" + declarations + "\n}\n", encoding="utf-8")
        output = directory / (name + ".ex")
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(compile_command([source], output), check=False)
            text = result.stdout + result.stderr
            require(result.returncode != 0 and re.search(diagnostic, text, re.I),
                    f"Named-type negative {name} did not fail for its expected reason:\n{text}")
            if published:
                require(output.read_bytes() == prior, f"Named-type negative {name} changed published output")
                abi = run(["elixir", "-r", output, TESTS / "value_types.exs", "abi"])
                require(abi.stdout.strip() == "value-types-abi-ok",
                        f"Named-type negative {name} left an unusable published library")
            else:
                require(not output.exists(), f"Named-type negative {name} published output")
    return 2 * len(cases)


def run_value_types(scratch: Path, dafny: Path) -> None:
    output, positive = source_checks(scratch, dafny)
    native_catalog_checks(scratch)
    negative = negative_checks(scratch, output)
    print(f"Named values: {positive} independent/official/native values, native tuple/real/arrow ABI, "
          f"{negative} proof/profile/publication failures")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-value-types-") as directory:
        run_value_types(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError) as error:
        raise SystemExit(str(error))
