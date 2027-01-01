#!/usr/bin/env python3
"""Native quoted AST, verified multi-source/HOF, and explicit trusted-FFI checks.

Imported run_advanced never builds the plugin. The standalone entry builds once.
All generated sources, beams, oracle files and Mix projects live in scratch space.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from advanced_ast import AST_COVERAGE, invalid_envelopes, negative_programs, positive_program

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
EXAMPLES = ROOT / "examples/advanced"
HOST = ROOT / "runtime/quoted_ast_host.exs"

# Public evidence index: docs must distinguish these source/ABI observations from
# the larger native-syntax transport exercised by AST_COVERAGE.
SOURCE_COVERAGE = {
    "whole_unit_linking": "include + separate roots; qualified, aliased, nested/default calls",
    "functional": "generic HOF, named captures, nested closures, shadowing, ADT/sequence arrows",
    "recursion": "decreasing self and mutually recursive functions",
    "symbol_identity": "df_Tick' and df_Tick_ are distinct callable public atoms",
    "trusted_ffi": "macro/function, Erlang module, ghost erasure, tuple ADT/sequence, closure in/out",
    "native_host": "live GenServer invokes generated policy; clean Mix compiles and runs adapters",
    "publication": "frontend/proof/trust/native failures preserve previous runnable output",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(command, *, data=None, cwd=ROOT, check=True):
    command = list(map(str, command))
    result = subprocess.run(command, input=data, text=True, encoding="utf-8", cwd=cwd,
                            capture_output=True, timeout=600,
                            env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1",
                                     DOTNET_CLI_TELEMETRY_OPTOUT="1", DOTNET_NOLOGO="1"))
    if check and result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {' '.join(command)}\n"
                           + result.stdout + result.stderr)
    return result


def compile_command(sources, output, *, native=(), allow=False):
    command = [sys.executable, ROOT / "tools/compile.py", *sources, "--output", output]
    for path in native:
        command.extend(["--native", path])
    if allow:
        command.append("--allow-externs")
    return command


def observations(result, cases, label):
    found = {}
    expected_ids = {case["id"] for case in cases}
    for line in result.stdout.splitlines():
        try:
            row = json.loads(line)
        except ValueError as error:
            raise RuntimeError(f"Non-JSON {label} observation: {line!r}") from error
        require(isinstance(row, dict) and set(row) == {"id", "value"}, f"Malformed {label}: {row!r}")
        require(row["id"] in expected_ids and row["id"] not in found, f"Unknown/duplicate {label} ID: {row!r}")
        found[row["id"]] = row["value"]
    require(set(found) == expected_ids, f"Missing {label} observations: {expected_ids - set(found)}")
    return found


def source_checks(scratch, dafny):
    sources = [EXAMPLES / "HigherOrder.dfy", EXAMPLES / "AdditionalRoot.dfy"]
    output = scratch / "advanced.ex"
    run(compile_command(sources, output))
    oracle = scratch / "AdvancedOracle"
    run([dafny, "build", "--target", "py", "--output", oracle,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", *sources])
    cases = []
    for n in (-10**80, -17, -1, 0, 1, 7, 31, 10**80):
        entries = [
            ("Advanced", "Observe", [n + 1, n * 2, n, n + 5, n + 8, 9,
                                      n + 23, n + 23, n + 17, n * 3, n + 29, n + 31]),
            ("Advanced", "Generic", [False, n >= 0]),
            ("Additional", "Linked", n * 2 + 18),
            ("$default", "DefaultAdvanced", n * 3 - 2),
        ]
        for module_name, function, expected in entries:
            cases.append({"id": f"{module_name}.{function}:{n}", "module": module_name,
                          "function": function, "args": [n], "expected": expected})
    for n in (0, 1, 2, 3, 10, 31, 64):
        cases.append({"id": f"recursion:{n}", "module": "Advanced", "function": "Recursion",
                      "args": [n], "expected": [n * (n + 1) // 2, int(n % 2 == 0), int(n % 2 == 1)]})
    payload = "".join(json.dumps({key: value for key, value in case.items() if key != "expected"}) + "\n" for case in cases)
    official = observations(run([sys.executable, TESTS / "advanced_oracle.py", str(oracle) + "-py"], data=payload), cases, "official Python")
    native = observations(run(["elixir", "-r", output, TESTS / "advanced_bridge.exs"], data=payload), cases, "native Elixir")
    for case in cases:
        identity = case["id"]
        encoded = [json.dumps(value, sort_keys=True) for value in (case["expected"], official[identity], native[identity])]
        require(encoded[0] == encoded[1] == encoded[2], f"Differential mismatch for {identity}: {encoded}")
    require(run(["elixir", "-r", output, TESTS / "advanced_symbols.exs"]).stdout.strip() == "advanced-symbols-ok",
            "Punctuated/native public symbol observations were not completed")
    return output, len(cases)


def ast_checks():
    program = positive_program()
    compiled = run(["elixir", HOST, "compile"], data=json.dumps({"ast": program}))
    modules = json.loads(compiled.stdout)
    expected = {"Elixir.AdvancedAst." + suffix for suffix in
                ("Record", "Macros", "Behaviour", "Implementation", "Measure", "Measure.Tuple", "Server", "Probe")}
    require(isinstance(modules, list) and set(modules) == expected,
            f"Unexpected actual Code.compile_quoted modules: {modules!r}")
    # Compilation executed each top-level assertion, including a real OTP call.
    failures = 0
    for name, term, diagnostic in negative_programs():
        result = run(["elixir", HOST, "compile"], data=json.dumps({"ast": term}), check=False)
        text = result.stdout + result.stderr
        require(result.returncode != 0 and re.search(diagnostic, text, re.I),
                f"AST semantic failure {name} did not fail at the relevant stage:\n{text}")
        require("SyntaxError" not in text, f"AST failure {name} masquerades as source parsing:\n{text}")
        failures += 1
    for index, envelope in enumerate(invalid_envelopes()):
        result = run(["elixir", HOST, "compile"], data=json.dumps(envelope), check=False)
        text = result.stdout + result.stderr
        require(result.returncode != 0 and re.search(r"tagged|value|keys|array|float|integer|base64|binary", text, re.I),
                f"Invalid tagged schema {index} was not rejected by decoding:\n{text}")
        require("quoted_ast_input.ex" not in text, f"Invalid schema {index} reached native compilation:\n{text}")
        failures += 1
    return failures


def interop_checks(scratch):
    output = scratch / "interop.ex"
    adapter = TESTS / "advanced_native.ex"
    host = TESTS / "advanced_host.ex"
    run(compile_command([EXAMPLES / "Interop.dfy"], output, native=[adapter, host], allow=True))
    # Compile together, just as publication does; no runtime proxy or source rewrite.
    beams = scratch / "interop-beams"
    beams.mkdir()
    run(["elixirc", "--warnings-as-errors", "-o", beams, adapter, host, output])
    observed = run(["elixir", "-pa", beams, TESTS / "advanced_interop.exs"])
    require(observed.stdout.strip() == "advanced-interop-ok", "Native FFI/OTP observations did not finish")
    # A real dependency-free project, not `mix run --no-compile` over external files.
    with tempfile.TemporaryDirectory(prefix="advanced-mix-", dir=scratch) as directory:
        project = Path(directory)
        lib = project / "lib"
        lib.mkdir()
        (project / "mix.exs").write_text('''defmodule AdvancedFixture.MixProject do
  use Mix.Project
  def project, do: [app: :advanced_fixture, version: "0.1.0", elixir: "~> 1.18", deps: []]
  def application, do: [extra_applications: [:logger]]
end
''', encoding="utf-8")
        shutil.copyfile(output, lib / "generated.ex")
        shutil.copyfile(adapter, lib / "native.ex")
        shutil.copyfile(host, lib / "host.ex")
        shutil.copyfile(TESTS / "advanced_interop.exs", project / "observe.exs")
        run(["mix", "compile", "--warnings-as-errors"], cwd=project)
        observed = run(["mix", "run", "--no-compile", "observe.exs"], cwd=project)
        require(observed.stdout.strip() == "advanced-interop-ok", "Mix did not execute the generated library/native host")


def negative_checks(scratch, previous):
    directory = scratch / "advanced-negative"
    directory.mkdir()
    adapter = TESTS / "advanced_native.ex"
    cases = []

    def source(name, text):
        path = directory / (name + ".dfy")
        path.write_text(text, encoding="utf-8")
        return path

    def add(name, text, diagnostic, *, native=(), allow=False):
        cases.append((name, [source(name, text)], list(native), allow, diagnostic))

    add("foreign_default_rejected", 'module Escape { function {:extern "AdvancedNative.Adapter", "offset"} F(x: int): int }',
        r"extern|trust|audit", native=[adapter])
    add("proof_failure", "module Bad { function F(): int ensures false { 0 } }", r"postcondition.*proved|verification.*error")
    add("unbound_symbol", "module Bad { function F(): int { Missing(1) } }", r"unresolved|does not exist|undeclared|unknown|resolution")
    add("source_arity", "module Bad { function F(x: int): int { x } function G(): int { F() } }", r"argument|arity|resolution")
    for escape, declaration in (
        ("verify_false", "function {:verify false} Skipped(): int ensures false { 0 }"),
        ("axiom", "lemma {:axiom} Lie() ensures false"),
    ):
        source("leaf_" + escape, "module IncludedEscape { " + declaration + " }")
        source("middle_" + escape, f'include "leaf_{escape}.dfy"\n')
        root = source("root_" + escape, f'include "middle_{escape}.dfy"\nmodule Clean {{ function F(): int {{ 0 }} }}')
        cases.append(("transitive_" + escape, [root], [], False, r"trust|audit|axiom|verify|assumption"))
    for escape in ("axiom", "verify false"):
        add("extern_" + escape.replace(" ", "_"),
            'module Escape { function {:extern "AdvancedNative.Adapter", "offset"} {:' + escape + '} F(x: int): int }',
            r"trust|audit|axiom|verify|assumption", native=[adapter], allow=True)
    add("missing_binding", 'module Escape { function {:extern "AdvancedNative.Adapter", "missing"} F(x: int): int }',
        r"missing/1", native=[adapter], allow=True)
    add("binding_arity", 'module Escape { function {:extern "AdvancedNative.Adapter", "offset"} F(x: int, y: int): int }',
        r"offset/2", native=[adapter], allow=True)
    add("macro_arity", 'module Escape { function {:extern "AdvancedNative.Adapter", "twice"} F(x: int, y: int): int }',
        r"twice/2", native=[adapter], allow=True)
    add("missing_module", 'module Escape { function {:extern "AdvancedNative.Absent", "call"} F(x: int): int }',
        r"Absent|not loaded|could not be found|not available", allow=True)
    exploding = directory / "exploding.ex"
    exploding.write_text('defmodule AdvancedNative.Exploding do\n  raise "advanced-native-compile-exception"\nend\n', encoding="utf-8")
    add("native_compile_exception", 'module Escape { function F(x: int): int { x } }',
        r"advanced-native-compile-exception", native=[exploding])

    prior = previous.read_bytes()
    for name, sources, native, allow, diagnostic in cases:
        output = directory / (name + ".ex")
        command = compile_command(sources, output, native=native, allow=allow)
        for published in (False, True):
            if published:
                shutil.copyfile(previous, output)
            result = run(command, check=False)
            text = result.stdout + result.stderr
            require(result.returncode != 0 and re.search(diagnostic, text, re.I),
                    f"Negative {name} did not fail for its expected reason:\n{text}")
            if published:
                require(output.read_bytes() == prior, f"Failure {name} corrupted a previously published library")
                observation = run(["elixir", "-r", output, TESTS / "advanced_symbols.exs"])
                require(observation.stdout.strip() == "advanced-symbols-ok", f"Previous output stopped running after {name}")
            else:
                require(not output.exists(), f"Failure {name} published a new output")
    return len(cases) * 2


def run_advanced(scratch: Path, dafny: Path) -> None:
    """Exercise an already-built backend; intentionally performs no plugin build."""
    scratch = Path(scratch) / "advanced"
    scratch.mkdir(parents=True)
    previous, differential_count = source_checks(scratch, Path(dafny))
    ast_negative_count = ast_checks()
    interop_checks(scratch)
    publication_count = negative_checks(scratch, previous)
    print(f"Advanced: {differential_count} exact official-Python/native comparisons; "
          f"{len(AST_COVERAGE)} asserted native AST families; {ast_negative_count} AST failures; "
          f"{publication_count} negative/publication checks; native FFI/GenServer and clean Mix execution")
    print("Finite staged-profile evidence; native contracts, macros and OTP hosts are trusted, not Dafny proofs.")


def main():
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    _, dafny = dafny_tool()
    require(shutil.which("elixir") and shutil.which("mix"), "Put Elixir 1.18+, Mix and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-advanced-") as directory:
        run_advanced(Path(directory), Path(dafny))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
