#!/usr/bin/env python3
"""Profile and measure the actual generated paired applications in the pinned shell.

stdout is one JSON document; compiler diagnostics go to stderr. The invoking
worktree supplies the host adapters and independent corpus, even for --repository.
"""
from __future__ import annotations

import argparse
import hashlib
import itertools
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from common import ROOT, ToolError, run

HOST = Path(__file__).with_suffix(".exs")
PROJECTS = ("access_policy", "batch_admission", "inventory_reservation", "invoice",
            "ledger_commands", "ranked_selection", "retry_schedule", "round_robin",
            "telemetry_pipeline", "workflow")


def bounded(value):
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return True
    if isinstance(value, int):
        return abs(value) <= 10**9
    if isinstance(value, list):
        return len(value) <= 256 and all(map(bounded, value))
    if isinstance(value, dict):
        return all(map(bounded, value.values()))
    return False


def weight(value):
    if isinstance(value, dict):
        return sum(map(weight, value.values()))
    if isinstance(value, list):
        return len(value) + sum(map(weight, value))
    return 0


def corpus():
    sys.path.insert(0, str(ROOT / "tests"))
    from check_projects import PROJECT_CASES
    from project_stress_cases import stress_inputs
    result = {}
    for name, inputs, expected in PROJECT_CASES:
        candidates = list(itertools.islice(inputs(), 4096)) + list(stress_inputs(name))
        valid = []
        seen = set()
        for value in candidates:
            if not bounded(value):
                continue
            answer = expected(value)
            key = json.dumps(value, sort_keys=True)
            if answer.get("status") == "ok" and key not in seen:
                seen.add(key)
                valid.append(value)
        # Largest valid bounded cases exercise real traversals rather than leading empties.
        valid.sort(key=weight, reverse=True)
        chosen = valid[:12]
        if not chosen:
            raise ToolError(f"No valid bounded corpus for {name}")
        if name == "ranked_selection":
            chosen.append({"scores": [((i * 37) % 211) - 100 for i in range(256)],
                           "threshold": -11, "limit": 73})
        result[name] = {"cases": [{"input": value, "expected": expected(value)} for value in chosen],
                        "elements_per_operation": sum(weight(value) for value in chosen)}
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument("--label", default="candidate")
    parser.add_argument("--mode", choices=("profile", "measure", "both"), default="both")
    parser.add_argument("--workloads", nargs="+", default=["all"],
                        help="Project names and/or eligibility; comma-separated names also accepted")
    args = parser.parse_args()
    names = [name for arg in args.workloads for name in arg.split(",")]
    if "all" in names:
        if names != ["all"]:
            parser.error("all must be used alone")
        names = list(PROJECTS) + ["eligibility"]
    unknown = set(names) - set(PROJECTS) - {"eligibility"}
    if unknown:
        parser.error("unknown workloads: " + ", ".join(sorted(unknown)))
    names = list(dict.fromkeys(names))
    repository = args.repository.expanduser().resolve()
    elixir, elixirc = shutil.which("elixir"), shutil.which("elixirc")
    if not elixir or not elixirc:
        raise ToolError("Run inside the pinned development shell (elixir/elixirc missing).")
    data = corpus()
    canonical = json.dumps(data, sort_keys=True, separators=(",", ":"))
    report = {"schema_version": 1, "label": args.label, "repository": str(repository),
              "harness_repository": str(ROOT), "corpus_sha256": hashlib.sha256(canonical.encode()).hexdigest(),
              "method": {"profile": "worker-only eprof call-time instrumentation; not speedup timing",
                         "measure": "separate untraced VM; seven fresh monitored workers, two warmups, calibrated repetitions; medians per whole operation",
                         "operation": "whole public application batch, or generated Eligible call; conversion/preparation in Sample is included",
                         "excluded": "compilation, VM startup, input construction, correctness checks",
                         "correctness": "independent full expected outputs before and after loops"},
              "compiled_projects": list(PROJECTS), "runs": []}
    print(run([sys.executable, str(repository / "tools/build_backend.py")], cwd=repository), end="", file=sys.stderr)
    with tempfile.TemporaryDirectory(prefix="dafny-generated-profile-") as temporary:
        scratch = Path(temporary)
        generated, payload, beams = scratch / "generated.ex", scratch / "corpus.json", scratch / "beams"
        beams.mkdir()
        sources = [repository / "examples/paired" / name / "dafny/model/Main.dfy" for name in PROJECTS]
        print(run([sys.executable, str(repository / "tools/compile.py"), *map(str, sources), "--output", str(generated)], cwd=repository), end="", file=sys.stderr)
        print(run([elixirc, "--warnings-as-errors", "-o", str(beams), str(generated)], cwd=repository), end="", file=sys.stderr)
        raw = generated.read_bytes()
        report["generated"] = {"bytes": len(raw), "lines": len(raw.splitlines()), "sha256": hashlib.sha256(raw).hexdigest()}
        payload.write_text(canonical)
        for name in names:
            for mode in (("profile", "measure") if args.mode == "both" else (args.mode,)):
                observed = run([elixir, "-pa", str(beams), str(HOST), mode, name, str(payload), str(ROOT), str(beams)], cwd=ROOT)
                try:
                    report["runs"].append(json.loads(observed))
                except json.JSONDecodeError as error:
                    raise ToolError(f"Host did not return one JSON object:\n{observed}") from error
    print(json.dumps(report, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ToolError, OSError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
