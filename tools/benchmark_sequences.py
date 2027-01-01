#!/usr/bin/env python3
"""Benchmark verified telemetry Map against native tuple-I/O mapping.

Run inside the pinned development shell:
    python3 tools/benchmark_sequences.py [--baseline /path/to/previously-generated.ex]

Build/verification diagnostics go to stderr; stdout is one JSON result document.
The optional baseline is loaded unchanged in a separate VM, not regenerated from Dafny.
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


SOURCE = ROOT / "examples/paired/telemetry_pipeline/dafny/model/Main.dfy"
HOST = ROOT / "tools/benchmark_sequences.exs"


def measure(elixir: str, generated: Path, variant: str) -> dict:
    # Each invocation loads exactly one generated library. In particular, a
    # baseline cannot redefine the current library's modules in the same VM.
    command = [elixir, "-r", str(generated), str(HOST), variant]
    try:
        result = subprocess.run(
            command, cwd=ROOT, text=True, encoding="utf-8",
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
    except OSError as error:
        raise ToolError(f"Could not run Elixir: {error}") from error
    if result.stderr:
        print(result.stderr, end="", file=sys.stderr)
    if result.returncode:
        raise ToolError(
            f"Benchmark failed ({result.returncode}): {' '.join(command)}\n{result.stdout}"
        )
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as error:
        raise ToolError(f"Benchmark did not produce JSON:\n{result.stdout}") from error


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--baseline", type=Path,
        help="Existing previously generated .ex library; measured unchanged in a separate VM.",
    )
    args = parser.parse_args()
    baseline = args.baseline.expanduser().resolve() if args.baseline is not None else None
    if baseline is not None and (not baseline.is_file() or baseline.suffix != ".ex"):
        raise ToolError(f"Expected an existing generated .ex baseline: {baseline}")
    elixir = shutil.which("elixir")
    if elixir is None:
        raise ToolError("Run inside the pinned development shell (elixir is missing).")

    # Use the production entrypoints: build once, then audit/prove/compile the
    # existing telemetry source without changing its algorithm or compiler flags.
    print(run([sys.executable, str(ROOT / "tools/build_backend.py")]), end="", file=sys.stderr)
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-sequence-benchmark-") as temporary:
        generated = Path(temporary) / "telemetry.ex"
        print(run([
            sys.executable, str(ROOT / "tools/compile.py"), str(SOURCE),
            "--output", str(generated),
        ]), end="", file=sys.stderr)
        current = measure(elixir, generated, "generated")
        rows = current["rows"]
        if baseline is not None:
            previous = measure(elixir, baseline, "baseline")
            if previous["environment"] != current["environment"]:
                raise ToolError("Current and baseline VMs reported different runtime environments.")
            rows.extend(previous["rows"])
        document = {
            "benchmark": "telemetry_map",
            "source": str(SOURCE.relative_to(ROOT)),
            "callback": "x * 3 - 2",
            "environment": current["environment"],
            "measurement": {
                "sizes": [128, 512, 2048],
                "trials": 7,
                "warmup_calls_per_trial": 8,
                "process": "fresh monitored BEAM process per trial",
                "timing": "repeated kernel calls only; VM startup, inputs, warmup and checks excluded",
                "reductions": "per-process reductions across the timed loop, including clock/accounting overhead",
            },
            "rows": rows,
        }
    print(json.dumps(document, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ToolError, OSError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
