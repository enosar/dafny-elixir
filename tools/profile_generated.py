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


def collections_values(size):
    return [((37 * index + 11 * size) % 257) - 128 for index in range(size)]


def collections_case(key, operation, values, *, right=None, first=0, limit=None,
                     value=-131, queries=None, profile=False):
    """Full integer/list oracle, independent of generated code and native alternatives."""
    right = [] if right is None else right
    queries = [] if queries is None else queries
    limit = len(values) if limit is None else limit
    if operation == "concat":
        expected = [*values, *right]
    elif operation == "prepend":
        expected = [value, *values]
    elif operation == "append":
        expected = [*values, value]
    elif operation in ("window", "tail"):
        expected = values[first:limit] if operation == "window" else values[first:]
    elif operation == "reverse":
        expected = list(reversed(values))
    elif operation == "contains":
        expected = value in values
    elif operation == "membership":
        expected = [query in values for query in queries]
    elif operation in ("build", "flags"):
        expected = queries.copy() if operation == "flags" else values.copy()
    elif operation == "read":
        expected = [values[position] for position in queries]
    else:
        raise ToolError(f"Unknown collection oracle operation: {operation}")
    encoded = json.dumps(expected, separators=(",", ":")).encode()
    return {"key": key, "operation": operation, "values": values, "right": right,
            "first": first, "limit": limit, "value": value, "queries": queries,
            "profile": profile, "expected": expected,
            "expected_sha256": hashlib.sha256(encoded).hexdigest()}


def collections_queries(values):
    return [values[(17 * index) % len(values)] if index % 2 == 0 else 1000 + index
            for index in range(32)]


def collections_corpus(native=False):
    cases = []
    if native:
        for size in (32, 33, 2048):
            values = collections_values(size)
            positions = [0, size // 2, size - 1, size // 2, 0]
            cases.extend([
                collections_case(f"read_{size}", "read", values, queries=positions,
                                 profile=size == 2048),
                collections_case(f"build_{size}", "build", values, profile=size == 2048),
            ])
            if size != 32:
                cases.append(collections_case(f"membership_{size}", "membership", values,
                                             queries=collections_queries(values),
                                             profile=size == 2048))
    else:
        for size in (8, 16, 32, 64, 128, 2048):
            values = collections_values(size)
            profiled = size == 2048
            cases.extend([
                collections_case(f"narrow_{size}", "window", values, first=size // 3,
                                 limit=size // 3 + 3, profile=profiled),
                collections_case(f"half_{size}", "window", values, first=size // 4,
                                 limit=size // 4 + size // 2, profile=profiled),
                collections_case(f"tail_{size}", "tail", values, first=size - 3,
                                 profile=profiled),
                collections_case(f"singleton_left_{size}", "prepend", values,
                                 profile=profiled),
                collections_case(f"singleton_right_{size}", "append", values,
                                 profile=profiled),
                collections_case(f"balanced_{size}", "concat", values,
                                 right=list(reversed(values)), profile=profiled),
            ])
        for count in (63, 64):
            cases.append(collections_case(f"window_count_{count}_128", "window",
                                         collections_values(128), first=1, limit=1 + count,
                                         profile=True))
        for size in (128, 2048):
            cases.append(collections_case(f"recursive_reverse_{size}", "reverse",
                                         collections_values(size), profile=size == 128))
        for size in (128, 2048):
            values = collections_values(size)
            cases.append(collections_case(f"membership_{size}", "membership", values,
                                         queries=collections_queries(values),
                                         profile=size == 2048))
        for size in (128, 512, 2048):
            row = collections_case(f"batch_flags_{size}", "flags",
                                   [(13 * index) % 97 for index in range(size)],
                                   queries=[(7 * index + 3) % 11 < 6 for index in range(size)],
                                   profile=size == 2048)
            row["input_formula"] = "Decision.Item(cost=(13*i) mod 97, accepted=((7*i+3) mod 11 < 6), next), i=0..n-1; terminal Decision.Done(17)"
            cases.append(row)
    huge = 10**80
    edges = []
    for key, values in (("empty", []), ("singleton", [-1]),
                        ("signed_bignum", [-huge, -1, 0, 1, huge + 3, -1])):
        if native:
            edges.extend([
                collections_case(f"{key}_build", "build", values),
                collections_case(f"{key}_read", "read", values,
                                 queries=[0, len(values) - 1, 0] if values else []),
                collections_case(f"{key}_membership", "membership", values,
                                 queries=[-huge, -1, 0, huge + 3, huge + 4]),
            ])
        else:
            for operation in ("concat", "prepend", "append", "window", "tail", "reverse"):
                edges.append(collections_case(f"{key}_{operation}", operation, values,
                                              value=huge + 3))
            edges.extend([
                collections_case(f"{key}_right_identity", "concat", [], right=values),
                collections_case(f"{key}_empty_window", "window", values,
                                 first=len(values), limit=len(values)),
                collections_case(f"{key}_empty_tail", "tail", values, first=len(values)),
                collections_case(f"{key}_contains_hit", "contains", values, value=-1),
                collections_case(f"{key}_contains_miss", "contains", values, value=huge + 4),
                collections_case(f"{key}_membership", "membership", values,
                                 queries=[-huge, -1, 0, huge + 3, huge + 4]),
            ])
    if not native:
        for size in (0, 1):
            edges.append(collections_case(f"batch_flags_edge_{size}", "flags",
                                          [0] * size, queries=[True] * size))
    return {
        "cases": cases, "untimed_cases": edges,
        "source_root": "examples/optimization/Collections.dfy",
        "module": "DafnyElixir.M_Collections",
        "abi": "generic type parameters erased; seq<T> is tuple; int is arbitrary-precision integer; bool is boolean",
        "flags_target": "DafnyElixir.M_BatchAdmission.df_Flags/1",
        "flags_abi": '{:"BatchAdmission.Decision.Item", cost_nat, accepted_bool, next} ending in {:"BatchAdmission.Decision.Done", 17}; complete chain constructed outside clock; Flags only (not Admit)',
        "oracle": "independent Python full list/integer model; every complete result checked with strict Elixir equality before/after loops",
        "input_formula": "values[i] = ((37*i + 11*n) mod 257) - 128; balanced right = reverse(values); singleton value = -131",
        "query_formula": "32 queries: values[(17*j) mod n] for even j; 1000+j for odd j (16 hits, 16 misses)",
        "expected_reporting": "complete expected outputs retained in corpus and checked; rows report SHA256 of compact Python JSON and result length, not duplicate large inputs/outputs",
        "native_only": native,
        "fairness": (
            "Representation study only, not Dafny map/list support or compiler/application speedups. "
            "Read tuples/lists/maps are prepared outside timing; build alternatives start from the same tuple "
            "and include construction plus ordered tuple materialization; membership MapSet index is freshly "
            "built inside every operation. No map iteration order is used. Integer-only domain, strict equality; "
            "no float coercion, approximate equality, or claims for arbitrary ADTs."
            if native else
            "Actual generated exports only; tuple inputs prepared outside timing; all slicing/concatenation/"
            "recursion and complete result materialization inside each operation. No native prototype baselines."
        ),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument("--label", default="candidate")
    parser.add_argument("--mode", choices=("profile", "measure", "both"), default="both")
    parser.add_argument("--workloads", nargs="+", default=["all"],
                        help="Project names, eligibility, call_heavy, collections, or collections_native; all retains the original PR13 workloads")
    args = parser.parse_args()
    names = [name for arg in args.workloads for name in arg.split(",")]
    if "all" in names:
        if names != ["all"]:
            parser.error("all must be used alone")
        names = list(PROJECTS) + ["eligibility"]
    unknown = set(names) - set(PROJECTS) - {"eligibility", "call_heavy", "collections", "collections_native"}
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
    for name in ("collections", "collections_native"):
        if name in names:
            data[name] = collections_corpus(native=name == "collections_native")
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
        selected_collections = [name for name in ("collections", "collections_native") if name in names]
        if selected_collections:
            sources.append(ROOT / "examples/optimization/Collections.dfy")
            for name in selected_collections:
                report[name] = {key: value for key, value in data[name].items()
                                if key not in ("cases", "untimed_cases")}
            report["compiled_sources"] = list(map(str, sources))
            report["method"]["operation"] += "; collections: one actual generated export; collections_native: explicitly labeled representation-only alternatives, not application/compiler wins"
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
