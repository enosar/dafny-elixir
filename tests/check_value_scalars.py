#!/usr/bin/env python3
"""Exact scalar source values, official backend differential, and native boundaries."""
from __future__ import annotations

from fractions import Fraction
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_advanced import compile_command, observations, require, run

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "examples/values/Scalars.dfy"
NATIVE = ROOT / "tests/value_scalars.exs"

ORACLE = """
import importlib, json, sys
sys.path.insert(0, sys.argv[1])
runtime = importlib.import_module('_dafny')
module = importlib.import_module('Scalars')
def encode(value):
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    if type(value) not in (int, bool):
        raise TypeError('unexpected scalar oracle result')
    return value
for line in sys.stdin:
    row = json.loads(line)
    result = getattr(module.default__, row['function'])(*row['args'])
    print(json.dumps({'id': row['id'], 'value': encode(result)}))
"""


def value_cases():
    cases = []

    def add(function, args, expected):
        cases.append({"id": f"{function}:{len(cases)}", "function": function,
                      "args": args, "expected": expected})

    huge = 10**150
    for a in (-huge - 1, -17, -3, -1, 0, 1, 3, 17, huge + 1):
        add("IntegralCasts", [a], [a, a])
        for b in (-huge + 7, -7, -2, 1, 2, 7, huge - 7):
            x = Fraction(a, b)
            add("RealArithmetic", [a, b],
                [value.numerator // value.denominator for value in
                 [x, x + Fraction(5, 4), x - Fraction(1, 8), x * Fraction(-5, 2), x * 2]] +
                [int(x < 0), int(x <= 0), int(x > 0), int(x >= 0), 1])
            remainder = a % abs(b)
            add("Euclidean", [a, b], [(a - remainder) // b, remainder])
    add("Precision", [], [True] * 6)
    add("Characters", [], [6, 65, 0x1F680, 101, 0x301, 10, 0, 1, 1, 1, 1, 1, 0, 0, 4])
    for n in (0, 1, 65, 0x301, 0xD7FF, 0xE000, 0x1F680, 0x10FFFF):
        add("CharacterCast", [n], n)
        add("CharacterReal", [n], n)
    add("Widths", [], [0] * 12 + [(1 << 65) - 1, (1 << 65) - 1, 255, 0])
    for width in (8, 130):
        mask = (1 << width) - 1
        for a, b in ((0, 1), (1, 1), (mask, 1), (mask, mask),
                     ((1 << (width - 1)) + 1, 3), (mask - 1, mask)):
            for k in (0, 1, width - 1, width):
                expected = [(a+b) & mask, (a-b) & mask, (a*b) & mask, a//b, a%b,
                            a & b, a | b, a ^ b, (~a) & mask, (-a) & mask,
                            (a << k) & mask, a >> k,
                            ((a << k) | (a >> (width-k))) & mask,
                            ((a >> k) | (a << (width-k))) & mask,
                            int(a < b), int(a <= b), int(a > b), int(a >= b), int(a == b), int(a != b)]
                add(f"Bits{width}", [a, b, k], expected)
    for n in (0, 1, 2, 255, huge):
        for m in (0, 1, 256, huge + 1):
            add("Ordinals", [n, m], [n, n+m, n, 1, int(n == 0), int(n > 0),
                                     int(n < m), int(n <= m), int(n > m), int(n >= m), n])
    for n in (0, 1, 65, 255):
        add("SmallOrdinal", [n], [n, n, n])
        add("ScalarCasts", [n], [n] * 10)
    for n in (0, 1, (1 << 64) + 1, (1 << 130) - 1):
        add("WideCasts", [n], [n] * 3)
    add("UserRotateName", [huge], huge + 7)
    return cases


def legacy_checks(scratch: Path, dafny: Path):
    # compile.py intentionally has no arbitrary-option escape hatch. Exercise the
    # backend's actual program option through a separately audited official CLI build.
    sys.path.insert(0, str(ROOT / "tools"))
    from common import PLUGIN, dotnet_tool
    source = scratch / "LegacyScalars.dfy"
    source.write_text(r'''module LegacyScalars {
  function Units(): seq<int> {
    var s := "A🚀\uD800";
    [|s|, s[0] as int, s[1] as int, s[2] as int, s[3] as int]
  }
  function Cast(n: int): int
    requires 0 <= n < 65536
  { (n as char) as int }
}
''', encoding="utf-8")
    audit = run([dafny, "audit", "--unicode-char:false", source])
    require("Dafny auditor completed with 0 findings" in audit.stdout, "Legacy scalar audit failed")
    output = scratch / "legacy-scalars"
    run([dafny, "build", "--target", "ex", "--plugin", PLUGIN, "--unicode-char:false",
         "--spill-translation", "--enforce-determinism", "--analyze-proofs", "--verify-included-files",
         "--optimize-erasable-datatype-wrapper:false", "--output", output, source])
    observed = run(["elixir", "-r", output.with_suffix(".ex"), NATIVE, "legacy"])
    require(observed.stdout.strip() == "value-scalars-legacy-ok", "Legacy UTF16 native checks failed")
    # Dafny 4.11's Python backend treats the astral literal as one Python character
    # even in UTF-16 mode. Use the official C# backend for this mode, not a broken oracle.
    entrypoint = scratch / "LegacyScalarMain.dfy"
    entrypoint.write_text(source.read_text(encoding="utf-8") +
                          '\nmethod Main() { print LegacyScalars.Units(), "\\n", LegacyScalars.Cast(57343), "\\n"; }\n',
                          encoding="utf-8")
    run([dafny, "translate", "cs", "--include-runtime", "--unicode-char:false",
         "--enforce-determinism", "--analyze-proofs", "--verify-included-files", entrypoint])
    # Compile the official source unchanged against .NET 8's framework assemblies.
    # Dafny's generated project requests old NuGet BCL packages, which cannot be
    # restored inside Nix's network-disabled check sandbox.
    config = scratch / "NuGet.Config"
    config.write_text('<configuration><packageSources><clear /></packageSources></configuration>\n',
                      encoding="utf-8")
    project = scratch / "LegacyScalarOracle.csproj"
    project.write_text("""<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net8.0</TargetFramework>
    <ImplicitUsings>enable</ImplicitUsings>
    <EnableDefaultCompileItems>false</EnableDefaultCompileItems>
  </PropertyGroup>
  <ItemGroup><Compile Include="LegacyScalarMain.cs" /></ItemGroup>
</Project>
""", encoding="utf-8")
    dotnet = dotnet_tool()
    binaries = scratch / "legacy-reference-bin"
    run([dotnet, "build", project, "--configfile", config, "--output", binaries,
         "--nologo", "--verbosity", "quiet"])
    result = run([dotnet, binaries / "LegacyScalarOracle.dll"])
    lines = result.stdout.splitlines()
    require(json.loads(lines[-2]) == [4, 65, 55357, 56960, 55296] and json.loads(lines[-1]) == 57343,
            "Official C# legacy UTF16 code-unit differential failed")


def negative_checks(scratch: Path, output: Path):
    preserved = output.read_bytes()
    failures = {
        "false-real-proof": "module Bad { function F(): real ensures false { 0.0 } }",
        "invalid-real-cast": "module Bad { function F(): int { 1.5 as int } }",
        "invalid-character": "module Bad { function F(): char { 0xD800 as char } }",
        "invalid-bv-cast": "module Bad { function F(): bv8 { 256 as bv8 } }",
        "invalid-ordinal": "module Bad { function F(): ORDINAL { -1 as ORDINAL } }",
        "invalid-shift": "module Bad { function F(): bv8 { (1 as bv8) << 9 } }",
        "invalid-rotation": "module Bad { function F(): bv8 { (1 as bv8).RotateLeft(9) } }",
    }
    for name, text in failures.items():
        source = scratch / f"{name}.dfy"
        source.write_text(text, encoding="utf-8")
        failed = run(compile_command([source], output), check=False)
        require(failed.returncode != 0, f"Invalid scalar source unexpectedly compiled: {name}")
        require(output.read_bytes() == preserved, f"Scalar failure replaced published library: {name}")
    return len(failures)


def run_value_scalars(scratch: Path, dafny: Path) -> None:
    scratch.mkdir(parents=True, exist_ok=True)
    output = scratch / "value-scalars.ex"
    run(compile_command([SOURCE], output))
    oracle = scratch / "ScalarOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", SOURCE])
    cases = value_cases()
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n"
                      for case in cases)
    official = observations(run([sys.executable, "-c", ORACLE, str(oracle) + "-py"], data=payload),
                            cases, "scalar official Python")
    native = observations(run(["elixir", "-r", output, NATIVE, "values"], data=payload),
                          cases, "scalar native Elixir")
    for case in cases:
        identity = case["id"]
        require(case["expected"] == official[identity] == native[identity],
                f"Scalar differential mismatch {identity}: independent={case['expected']!r}, "
                f"official={official[identity]!r}, native={native[identity]!r}")
    require(run(["elixir", "-r", output, NATIVE]).stdout.strip() == "value-scalars-abi-ok",
            "Scalar native ABI/effect/boundary checks failed")
    legacy_checks(scratch, dafny)
    failures = negative_checks(scratch, output)
    print(f"Value scalars: {len(cases)} independent/official/native observations, native ABI/effect boundaries, "
          f"Unicode and legacy UTF16 modes, {failures} proof/publication failures")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-value-scalars-") as directory:
        run_value_scalars(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
