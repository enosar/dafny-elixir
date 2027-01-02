#!/usr/bin/env python3
"""Exact call/chain/pattern behavior, including callbacks and public failures.

The imported runner reuses the built plugin. This gate uses the benchmark's
independent values and semantic observations, but never times operations or
asserts BEAM instruction layout, speedup ratios or incidental case counts.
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
PROVIDERS = {"Opportunity.CallChains", "Opportunity.Patterns", "Opportunity.AccessChains"}


def run_call_patterns(scratch: Path) -> None:
    scratch = Path(scratch) / "call-patterns"
    scratch.mkdir(parents=True)
    catalog = json.loads((ROOT / "tools/opportunities/catalog.json").read_text(encoding="utf-8"))
    groups = [group for group in catalog["groups"] if group["module"] in PROVIDERS]
    sources = sorted({ROOT / source for group in groups for source in group["sources"]})
    hosts = [ROOT / group["host"] for group in groups]
    output = scratch / "call-patterns.ex"
    run(compile_command(sources, output))
    beams = scratch / "beams"
    beams.mkdir()
    run(["elixirc", "--warnings-as-errors", "-o", beams, output, *hosts])
    selection = scratch / "selection.json"
    selection.write_text(json.dumps({
        "modules": [group["module"] for group in groups],
        "families": sorted({family["id"] for group in groups for family in group["families"]}),
        "check_only": True, "inspect_beam": False,
    }), encoding="utf-8")
    native = run(["elixir", "-pa", beams, ROOT / "tools/benchmark_opportunities.exs", selection])
    try:
        report = json.loads(native.stdout)
    except ValueError as error:
        raise RuntimeError(f"Malformed call/pattern report: {native.stdout!r}") from error
    require(report["timed_cases"] == 0, "Correctness gate must not run timing trials")
    print(f"Calls/chains/patterns: {report['checked_cases']} independent exact cases; "
          f"{len(report['semantic_checks'])} callback/order/throw/exception/unmatched-input observations; "
          "no timing or opcode assertions")


def main() -> None:
    sys.path.insert(0, str(ROOT / "tools"))
    from common import dafny_tool
    dafny_tool()
    require(shutil.which("elixir") and shutil.which("elixirc"), "Put Elixir 1.18+ and OTP tools on PATH")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-call-patterns-") as directory:
        run_call_patterns(Path(directory))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error))
