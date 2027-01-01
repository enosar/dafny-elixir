#!/usr/bin/env python3
"""Measure current generated code against exact-result native optimization probes.

These are candidate lowering/algorithm prototypes, NOT implemented generator
optimizations. Run in the pinned Nix shell; stdout is one JSON report and build,
proof and progress diagnostics go to stderr. Preparation specific to a candidate
is inside its timed operation. No wall-time threshold is a correctness test.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from common import ROOT, ToolError, run

CATALOG = ROOT / "tools/opportunities/catalog.json"
HOST = Path(__file__).with_suffix(".exs")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=CATALOG)
    parser.add_argument("--check-only", action="store_true", help="Run exact comparisons without timing trials.")
    parser.add_argument("--families", nargs="+", help="Limit the investigation to named transformation families.")
    args = parser.parse_args()
    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    groups = catalog["groups"]
    known = {family["id"] for group in groups for family in group["families"]}
    requested = set(args.families or known)
    if missing := requested - known:
        raise ToolError("Unknown families: " + ", ".join(sorted(missing)))
    selected = [group for group in groups if requested.intersection(family["id"] for family in group["families"])]
    for binary in ("elixir", "elixirc"):
        if shutil.which(binary) is None:
            raise ToolError(f"Run inside the pinned development shell ({binary} is missing).")
    sources = sorted({str((ROOT / source).resolve()) for group in selected for source in group["sources"]})
    hosts = [str((ROOT / group["host"]).resolve()) for group in selected]
    print(run([sys.executable, str(ROOT / "tools/build_backend.py")]), end="", file=sys.stderr)
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-opportunities-") as temporary:
        scratch = Path(temporary)
        generated = scratch / "opportunities.ex"
        print(run([sys.executable, str(ROOT / "tools/compile.py"), *sources, "--output", str(generated)]),
              end="", file=sys.stderr)
        beams = scratch / "beams"
        beams.mkdir()
        print(run(["elixirc", "--warnings-as-errors", "-o", str(beams), str(generated), *hosts]),
              end="", file=sys.stderr)
        selection = scratch / "selection.json"
        selection.write_text(json.dumps({"modules": [group["module"] for group in selected],
                                        "families": sorted(requested), "check_only": args.check_only}), encoding="utf-8")
        command = ["elixir", "-pa", str(beams), str(HOST), str(selection)]
        try:
            observed = subprocess.run(command, cwd=ROOT, capture_output=True, text=True,
                                      encoding="utf-8", timeout=1800)
        except (OSError, subprocess.TimeoutExpired) as error:
            raise ToolError(f"Could not execute opportunity probes: {error}") from error
        if observed.stderr:
            print(observed.stderr, end="", file=sys.stderr)
        if observed.returncode:
            raise ToolError(f"Opportunity probes failed ({observed.returncode}):\n{observed.stdout}")
        try:
            report = json.loads(observed.stdout)
        except json.JSONDecodeError as error:
            raise ToolError(f"Opportunity probes did not produce JSON:\n{observed.stdout}") from error
    report["baseline_commit"] = catalog["baseline_commit"]
    report["scope"] = "Current generated code versus native prototypes; no production compiler optimization is implemented here."
    report["families"] = [family for group in selected for family in group["families"] if family["id"] in requested]
    print(json.dumps(report, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ToolError, OSError, ValueError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
