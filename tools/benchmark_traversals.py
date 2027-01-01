#!/usr/bin/env python3
"""Measure checked tuple slices and generated traversal/pipeline kernels.

Run inside the pinned development shell. Compare separate worktrees without
changing source algorithms or loading two implementations in the same VM:
    python3 tools/benchmark_traversals.py --repository /path/to/base --label baseline
    python3 tools/benchmark_traversals.py --label candidate

Build/proof diagnostics go to stderr; stdout is one JSON report. No timing
threshold is a correctness assertion. Generated libraries stay in scratch space.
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

HOST = Path(__file__).with_suffix(".exs")
PROJECTS = ("telemetry_pipeline", "ranked_selection")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, default=ROOT,
                        help="Compiler/source worktree to measure; defaults to this worktree.")
    parser.add_argument("--label", default="candidate")
    args = parser.parse_args()
    repository = args.repository.expanduser().resolve()
    elixir = shutil.which("elixir")
    if elixir is None:
        raise ToolError("Run inside the pinned development shell (elixir is missing).")
    print(run([sys.executable, str(repository / "tools/build_backend.py")], cwd=repository),
          end="", file=sys.stderr)
    rows, profiles = [], []
    environment = None
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-traversal-benchmark-") as temporary:
        for project in PROJECTS:
            generated = Path(temporary) / (project + ".ex")
            source = repository / "examples/paired" / project / "dafny/model/Main.dfy"
            print(run([sys.executable, str(repository / "tools/compile.py"), str(source),
                       "--output", str(generated)], cwd=repository), end="", file=sys.stderr)
            observed = run([elixir, str(HOST), args.label, project, str(generated), str(repository)],
                           cwd=repository)
            try:
                observations = [json.loads(line) for line in observed.splitlines()]
            except json.JSONDecodeError as error:
                raise ToolError(f"Benchmark did not produce JSON rows:\n{observed}") from error
            for row in observations:
                if row.get("kind") == "environment":
                    current = {key: value for key, value in row.items() if key != "kind"}
                    if environment is not None and environment != current:
                        raise ToolError("Benchmark projects reported different runtime environments.")
                    environment = current
                elif row.get("kind") == "profile":
                    profiles.append(row)
                else:
                    rows.append(row)
    print(json.dumps({
        "benchmark": "generated_traversals",
        "repository": str(repository), "variant": args.label,
        "environment": environment,
        "measurement": {
            "trials": 7, "warmup_calls_per_trial": 2,
            "process": "fresh monitored BEAM process per trial",
            "timing": "kernel loop only; excludes startup, compilation, input construction and checks",
            "reductions": "caller-process reductions, including clock/accounting overhead",
            "correctness": "independent exact expected values before and after every timed loop",
        },
        "rows": rows, "profiles": profiles,
    }, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ToolError, OSError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
