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


def call_heavy_lane(value, bias, position, lane):
    """Closed-form lane oracle, independent of the source's staged factories."""
    if lane == 0:
        return (8 * value + 2 * bias - 4 * position - 6 if position % 2 == 0
                else -8 * value - bias + 5 * position + 6)
    if lane == 1:
        settled = -8 * value - 11 * position + 8
        if position % 3 != 0:
            settled = -settled
        return settled + bias if position % 2 == 0 else position - settled
    if lane == 2:
        return (8 * value + 4 * bias - position - 12 if position % 2 == 0
                else -8 * value - 5 * bias + 2 * position + 12)
    settled = 14 * bias - 8 * value - 8 * position
    if position % 3 != 0:
        settled = -settled
    return settled + bias if position % 2 == 0 else -position - settled


def call_heavy_expected(values, seed, start):
    """Integer/domain model: route signs/codes, two passes, complete summaries."""
    def route(value, position, bias, lane):
        prepared = value * (1 if lane % 2 == 0 else -1) + lane
        return call_heavy_lane(prepared, bias, position, lane) + bias - lane

    first = [route(value, start + index, seed + (start + index) % 7 - 3,
                   (start + index) % 4) for index, value in enumerate(values)]
    second = [route(value, start + index, seed + (start + index) % 7 - 6,
                    (start + index + 1) % 4) for index, value in enumerate(first)]
    return [first, second, [len(values), sum(first), sum(second),
                           sum(value if index % 2 == 0 else -value
                               for index, value in enumerate(second))]]


def call_heavy_corpus():
    def case(key, values, seed, start, formula):
        return {"key": key, "input": {"values": values, "seed": seed, "start": start},
                "input_formula": formula, "expected": call_heavy_expected(values, seed, start)}

    cases = [
        case(f"staged_{size}",
             [((index * 37 + size * 11) % 2003) - 1001 + (index % 5) * 13
              for index in range(size)], seed, start,
             "value[i] = ((37*i + 11*size) mod 2003) - 1001 + 13*(i mod 5)")
        for size, seed, start in [(128, -11, -9), (512, 17, 6), (2048, -23, -13)]
    ]
    huge = 10**80
    untimed = [
        case("empty", [], huge, -huge, "empty input; arbitrary-precision seed/start"),
        case("signed", [0, -1, 1, -31, 37, -99, 101], -17, -5,
             "explicit signed values and negative starting position"),
        case("bignum", [-huge, huge + 3, 0, -1, 2**130, -(2**127)], huge + 7,
             -(10**20) + 7, "signed 80-digit values, seed and negative 21-digit position"),
    ]
    return {"cases": cases, "untimed_cases": untimed,
            "source_root": "examples/optimization/call_heavy/Main.dfy",
            "target": "DafnyElixir.M_CallHeavy.df_Run/3",
            "abi": "Run(tuple_of_integers, integer_seed, integer_start) -> {first_tuple, second_tuple, summary_tuple}",
            "oracle": "independent Python arbitrary-precision integer model; closed-form lane equations, not generated code or factory helpers",
            "passes": 2, "stages_per_lane": 12,
            "stages": ["Normalize", "Center", "Reweight", "Compensate", "Reverse",
                       "Position", "Blend", "Balance", "Fold", "Sandwich", "Compose", "Settle"],
            "routing": "position=start+i; first lane=position mod 4; second lane=(position+1) mod 4; lane codes North/East/South/West=0/1/2/3",
            "bias": "first=seed+(position mod 7)-3; second=seed+(position mod 7)-6",
            "summary": ["input length", "sum of first pass", "sum of second pass",
                        "alternating sum of second pass, starting positive"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument("--label", default="candidate")
    parser.add_argument("--mode", choices=("profile", "measure", "both"), default="both")
    parser.add_argument("--workloads", nargs="+", default=["all"],
                        help="Project names, eligibility, or call_heavy; all retains the original PR13 workloads")
    args = parser.parse_args()
    names = [name for arg in args.workloads for name in arg.split(",")]
    if "all" in names:
        if names != ["all"]:
            parser.error("all must be used alone")
        names = list(PROJECTS) + ["eligibility"]
    unknown = set(names) - set(PROJECTS) - {"eligibility", "call_heavy"}
    if unknown:
        parser.error("unknown workloads: " + ", ".join(sorted(unknown)))
    names = list(dict.fromkeys(names))
    repository = args.repository.expanduser().resolve()
    elixir, elixirc = shutil.which("elixir"), shutil.which("elixirc")
    if not elixir or not elixirc:
        raise ToolError("Run inside the pinned development shell (elixir/elixirc missing).")
    data = corpus()
    if "call_heavy" in names:
        data["call_heavy"] = call_heavy_corpus()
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
        if "call_heavy" in names:
            sources.append(ROOT / "examples/optimization/call_heavy/Main.dfy")
            report["compiled_sources"] = list(map(str, sources))
            report["call_heavy"] = data["call_heavy"]
            report["method"]["operation"] += "; call_heavy calls generated Run/3 for both full retained passes and the summary, without host conversion in the loop"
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
