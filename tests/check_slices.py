#!/usr/bin/env python3
"""Verify slicing kernels and exercise checked native/generated tuple slicing.

Imported run_slices reuses the built plugin. The standalone command builds once;
all generated code stays in scratch space. No timing threshold is a correctness
assertion, and every observation executes the actual runtime or generated entry.
"""
from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from check_advanced import compile_command, require, run

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "examples/optimization/SliceKernels.dfy"
HOST = ROOT / "tests/sequence_slicing.exs"


def run_slices(scratch: Path) -> None:
    scratch = Path(scratch) / "slices"
    scratch.mkdir(parents=True)
    output = scratch / "slices.ex"
    run(compile_command([SOURCE], output))
    native = run(["elixir", "-r", output, HOST])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed slicing native report: {native.stdout!r}") from error
    require(report.get("status") == "sequence-slicing-ok", "Native slicing checks did not complete")
    print(f"Sequence slices: {report['windows']} reference windows, {report['checks']} assertions; "
          "exhaustive small values/ranges, shape boundaries, invalid types/bounds, "
          "nested tuples, deferred functions/exceptions and generated implicit tails")


def main() -> None:
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    dafny_tool()
    require(shutil.which("elixir"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-slices-") as directory:
        run_slices(Path(directory))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error))
