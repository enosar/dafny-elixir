#!/usr/bin/env python3
"""Run real Mix project pairs and compare independent native/model implementations.

The Python expectations below specify domain behavior independently of both
Elixir implementations. Dafny sources are verified, audited and compiled with
the real plugin; no model algorithms are reimplemented in the Dafny adapters.
All generated code and Mix artifacts stay in temporary project copies.
"""
from __future__ import annotations

import argparse
import itertools
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from time import perf_counter

sys.dont_write_bytecode = True

from check_advanced import compile_command, observations, require, run
from project_cases import (
    access_policy, inventory_reservation, ledger_commands, ranked_selection,
    retry_schedule, round_robin, telemetry_pipeline,
)
from project_cases.common import integer
from project_stress_cases import stress_inputs

ROOT = Path(__file__).resolve().parents[1]
PROJECTS = ROOT / "examples/paired"
FEATURE_MODES = ("capture_pipe", "lazy_stream", "protocol_macro", "tasks", "supervised_restart")


def invoice_expected(value):
    keys = ("unit_price", "quantity", "discount_bps", "tax_bps")
    if (not isinstance(value, dict) or any(key not in value for key in keys)
            or not all(integer(value[key]) for key in keys)
            or value["unit_price"] < 0 or value["quantity"] < 0
            or not 0 <= value["discount_bps"] <= 10_000
            or not 0 <= value["tax_bps"] <= 10_000):
        return {"status": "error", "reason": "invalid_invoice"}
    subtotal = value["unit_price"] * value["quantity"]
    discount, _ = divmod(subtotal * value["discount_bps"], 10_000)
    net = subtotal - discount
    tax, _ = divmod(net * value["tax_bps"], 10_000)
    return {"status": "ok", "subtotal": subtotal, "discount": discount,
            "net": net, "tax": tax, "total": net + tax}


def invoice_inputs():
    keys = ("unit_price", "quantity", "discount_bps", "tax_bps")
    for values in itertools.product((0, 1, 17, 99, 10_001, 10**80 + 19),
                                    (0, 1, 2, 11), (0, 1, 1250, 3333, 9999, 10_000),
                                    (0, 1, 999, 5000, 10_000)):
        yield dict(zip(keys, values))
    base = dict(zip(keys, (999, 3, 1000, 2000)))
    yield {**base, "ignored": "metadata"}
    for key in keys:
        yield {field: value for field, value in base.items() if field != key}
        for bad in (-1, True, 1.0, "1", None, []):
            yield {**base, key: bad}
    for key in ("discount_bps", "tax_bps"):
        yield {**base, key: 10_001}
    yield from (None, False, [], 17, "invoice", {})


def batch_expected(value):
    if (not isinstance(value, dict) or "budget" not in value or "costs" not in value
            or not integer(value["budget"]) or value["budget"] < 0
            or not isinstance(value["costs"], list)
            or any(not integer(cost) or cost < 0 for cost in value["costs"])):
        return {"status": "error", "reason": "invalid_batch"}
    remaining = value["budget"]
    accepted = []
    for cost in value["costs"]:
        fits = cost <= remaining
        accepted.append(fits)
        if fits:
            remaining -= cost
    return {"status": "ok", "remaining": remaining, "accepted": accepted}


def batch_inputs():
    for size in range(5):
        for costs in itertools.product((0, 1, 3, 9), repeat=size):
            for budget in range(9):
                yield {"budget": budget, "costs": list(costs)}
    huge = 10**90
    yield {"budget": huge, "costs": [huge - 1, 2, 1, 0]}
    yield {"budget": huge, "costs": [huge + 1, huge, 0]}
    yield {"budget": 0, "costs": [0] * 128}
    yield {"budget": 11, "costs": [6, 5, 4, 3, 2, 1]}
    yield {"budget": 11, "costs": [1, 2, 3, 4, 5, 6]}
    yield {"budget": 2, "costs": [3, 1, 0], "ignored": True}
    for bad in (-1, True, 1.0, "1", None, []):
        yield {"budget": bad, "costs": [1]}
    for bad in (-1, True, 1.0, "1", None, [], {}):
        yield {"budget": 2, "costs": [1, bad, 0]}
    for bad in (None, "1", 1, False, {}):
        yield {"budget": 2, "costs": bad}
    yield from (None, False, [], 17, "batch", {}, {"budget": 2}, {"costs": []})


STATES = ("queued", "running", "succeeded", "failed", "cancelled")
EVENTS = ("start", "succeed", "fail", "retry", "cancel")
# Successful transitions are a declarative specification, not generated-code
# dispatch. Terminal and capacity precedence are checked before this table.
TRANSITIONS = {
    ("queued", "start"): ("running", 1),
    ("running", "succeed"): ("succeeded", 0),
    ("running", "fail"): ("failed", 0),
    ("failed", "retry"): ("queued", 0),
    ("queued", "cancel"): ("cancelled", 0),
    ("running", "cancel"): ("cancelled", 0),
    ("failed", "cancel"): ("cancelled", 0),
}


def workflow_expected(value):
    keys = ("state", "event", "attempt", "max_attempts")
    if (not isinstance(value, dict) or any(key not in value for key in keys)
            or value["state"] not in STATES or value["event"] not in EVENTS
            or not integer(value["attempt"]) or not integer(value["max_attempts"])
            or not 0 <= value["attempt"] <= value["max_attempts"]):
        return {"status": "error", "reason": "invalid_workflow"}
    state, event, attempt = value["state"], value["event"], value["attempt"]
    key = (state, event)
    reason = ("terminal" if state in ("succeeded", "cancelled") else
              "attempts_exhausted" if key in (("queued", "start"), ("failed", "retry"))
              and attempt == value["max_attempts"] else
              "invalid_transition" if key not in TRANSITIONS else "ok")
    accepted = reason == "ok"
    next_state, increment = TRANSITIONS[key] if accepted else (state, 0)
    return {"status": "ok", "accepted": accepted, "state": next_state,
            "attempt": attempt + increment, "reason": reason}


def workflow_inputs():
    for maximum in (0, 1, 2, 4, 10**70):
        attempts = range(maximum + 1) if maximum < 5 else (0, 1, maximum - 1, maximum)
        for state, event, attempt in itertools.product(STATES, EVENTS, attempts):
            yield {"state": state, "event": event, "attempt": attempt, "max_attempts": maximum}
    base = {"state": "queued", "event": "start", "attempt": 0, "max_attempts": 2}
    yield {**base, "ignored": 99}
    for key in base:
        yield {field: value for field, value in base.items() if field != key}
    for key in ("state", "event"):
        for bad in (None, False, 1, [], {}, "unknown"):
            yield {**base, key: bad}
    for key in ("attempt", "max_attempts"):
        for bad in (-1, True, 1.0, "1", None, []):
            yield {**base, key: bad}
    yield {**base, "attempt": 3}
    yield from (None, False, [], 17, "workflow", {})


PROJECT_CASES = (
    ("invoice", invoice_inputs, invoice_expected),
    ("batch_admission", batch_inputs, batch_expected),
    ("workflow", workflow_inputs, workflow_expected),
    ("inventory_reservation", inventory_reservation.inputs, inventory_reservation.expected),
    ("ledger_commands", ledger_commands.inputs, ledger_commands.expected),
    ("retry_schedule", retry_schedule.inputs, retry_schedule.expected),
    ("telemetry_pipeline", telemetry_pipeline.inputs, telemetry_pipeline.expected),
    ("access_policy", access_policy.inputs, access_policy.expected),
    ("ranked_selection", ranked_selection.inputs, ranked_selection.expected),
    ("round_robin", round_robin.inputs, round_robin.expected),
)


def feature_stress(project: Path, cases: list[dict], payload: Path, label: str) -> tuple[int, float]:
    expected = [
        {"id": f"{case['id']}|{mode}", "input": case["input"], "expected": case["expected"]}
        for mode in FEATURE_MODES for case in cases
    ]
    started = perf_counter()
    result = run(["mix", "run", "--no-compile", ROOT / "tests/project_feature_runner.exs", payload],
                 cwd=project)
    seconds = perf_counter() - started
    # Intentional worker failures are asserted by the host, not hidden. Keep
    # their native diagnostics in CI logs without polluting JSON observations.
    if result.stderr:
        print(result.stderr, file=sys.stderr, end="")
    observed = observations(result, expected, f"{label}/native-features")
    for case in expected:
        require(json.dumps(case["expected"], sort_keys=True)
                == json.dumps(observed[case["id"]], sort_keys=True),
                f"{label} feature mismatch for {case['id']}: input={case['input']!r}; "
                f"expected={case['expected']!r}; observed={observed[case['id']]!r}")
    print(f"Feature stress {label}: {len(expected)} exact results across {len(FEATURE_MODES)} modes; "
          f"host wall {seconds:.3f}s (includes VM startup)")
    return len(expected), seconds


def run_projects(scratch: Path, *, project_names: list[str] | None = None) -> None:
    """Exercise selected pairs with an already-built backend; default is all pairs."""
    requested = set(project_names or ())
    unknown = requested - {name for name, _, _ in PROJECT_CASES}
    if unknown:
        raise ValueError(f"Unknown project pairs: {sorted(unknown)}")
    selected = tuple(pair for pair in PROJECT_CASES if not requested or pair[0] in requested)
    destination = Path(scratch) / "paired-projects"
    destination.mkdir(parents=True)
    shutil.copyfile(PROJECTS / "runner.exs", destination / "runner.exs")
    total = rejected = feature_total = feature_rejected = 0
    feature_seconds = 0.0
    for name, inputs, expected in selected:
        pair = destination / name
        shutil.copytree(PROJECTS / name, pair,
                        ignore=shutil.ignore_patterns("_build", "generated", ".elixir_ls"))
        model = pair / "dafny"
        run(compile_command([model / "model/Main.dfy"], model / "generated/model.ex"))
        cases = [{"id": f"{name}:{index}", "input": value, "expected": expected(value)}
                 for index, value in enumerate(inputs())]
        payload = "".join(json.dumps({"id": case["id"], "input": case["input"]}) + "\n"
                          for case in cases)
        stressed = [
            {"id": f"{name}:stress:{index}", "input": value, "expected": expected(value)}
            for index, value in enumerate(stress_inputs(name))
        ]
        stress_payload = pair / "feature-inputs.jsonl"
        stress_payload.write_text(
            "".join(json.dumps({"id": case["id"], "input": case["input"]}) + "\n"
                    for case in stressed), encoding="utf-8")
        for implementation in ("elixir", "dafny"):
            project = pair / implementation
            shutil.copyfile(ROOT / "tests/project_feature_host.ex",
                            project / "lib/project_feature_host.ex")
            # Explicit dev compilation proves the published project works without
            # test-only modules; ExUnit independently executes its acceptance suite.
            run(["mix", "compile", "--warnings-as-errors"], cwd=project)
            run(["mix", "test", "--warnings-as-errors", "--seed", "0"], cwd=project)
            observed = observations(
                run(["mix", "run", "--no-compile", "../../runner.exs"], cwd=project, data=payload),
                cases, f"{name}/{implementation}")
            for case in cases:
                require(json.dumps(case["expected"], sort_keys=True)
                        == json.dumps(observed[case["id"]], sort_keys=True),
                        f"{name}/{implementation} mismatch for {case['id']}: "
                        f"input={case['input']!r}; expected={case['expected']!r}; "
                        f"observed={observed[case['id']]!r}")
            count, seconds = feature_stress(project, stressed, stress_payload,
                                            f"{name}/{implementation}")
            feature_total += count
            feature_seconds += seconds
        negative = sum(case["expected"]["status"] == "error" for case in cases)
        print(f"Paired {name}: {len(cases)} exact handwritten/generated/reference results "
              f"({negative} invalid inputs); both Mix/ExUnit projects passed")
        total += len(cases)
        rejected += negative
        feature_rejected += sum(case["expected"]["status"] == "error" for case in stressed)
    print(f"Paired projects: {len(selected)} pairs / {len(selected) * 2} real Mix projects; {total} input cases, "
          f"{total * 2} implementation/reference comparisons, {rejected} invalid inputs")
    print(f"Native feature stress: {len(selected) * 2} Mix projects; {len(FEATURE_MODES)} modes; "
          f"{feature_total} exact implementation/reference results; "
          f"{feature_rejected} invalid input cases per implementation; "
          f"host wall sum {feature_seconds:.3f}s (not a benchmark)")
    print("Finite differential evidence, not a proof of Elixir equivalence or external I/O behavior.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", action="append", choices=[name for name, _, _ in PROJECT_CASES],
                        help="Run one project pair; repeat to select several. Default: all pairs.")
    args = parser.parse_args()
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-paired-") as directory:
        run_projects(Path(directory), project_names=args.project)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
