#!/usr/bin/env python3
"""Build once, verify real fixtures, and compare native Elixir with official Python.

Run from the repository root: python3 tests/check.py
DAFNY_HOME selects the pinned Dafny distribution; DOTNET is honored by the build
and compile tools. Elixir 1.18 / OTP 28 must be on PATH (uses built-in JSON).
All generated programs, Python caches, BEAMs, and proof mutations are temporary.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from vectors import adt, checkpoint_vectors, matrix_vectors, seq, targeted_checkpoints
from check_advanced import run_advanced
from check_projects import run_projects
from check_sequences import run_sequences
from check_filters import run_filters
from check_slices import run_slices
from check_scalar_traversal import run_scalar_traversal
from check_stateful import run_stateful
from check_factory_apply import run_factory_apply
from check_datatype_collectors import run_datatype_collectors

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
VERSION = "4.11.0"
PROOF_FAILURE = re.compile(r"postcondition could not be proved|assertion might not hold", re.I)
FRONTEND_FAILURE = re.compile(r"parse errors? detected|resolution/type errors?|resolver errors?|syntax error", re.I)
LOCATION = re.compile(r"\.dfy\(\d+,\d+\)|\.dfy:\d+(?::\d+)?")


def require(condition, message):
    if not condition:
        raise RuntimeError(message)

def same(left, right):
    # Python's True == 1 must not mask a wrong native bool/int representation.
    return json.dumps(left, sort_keys=True) == json.dumps(right, sort_keys=True)


def run(command, *, data=None, check=True):
    result = subprocess.run(list(map(str, command)), cwd=ROOT, input=data, text=True,
                            capture_output=True, timeout=600,
                            env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
    if check and result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {' '.join(map(str, command))}\n"
                           + result.stdout + result.stderr)
    return result


def wire_requests(vectors):
    return "".join(json.dumps({key: value for key, value in item.items() if key != "expected"},
                              separators=(",", ":")) + "\n" for item in vectors)


def receipts(result, vectors, label):
    expected = {item["id"] for item in vectors}
    require(len(expected) == len(vectors), f"Duplicate requested IDs in {label}")
    found = {}
    for number, line in enumerate(result.stdout.splitlines(), 1):
        try:
            receipt = json.loads(line)
        except ValueError as error:
            raise RuntimeError(f"Non-JSON {label} output at line {number}: {line!r}") from error
        require(isinstance(receipt, dict) and "id" in receipt, f"Missing {label} receipt ID: {receipt!r}")
        case_id = receipt["id"]
        require(case_id in expected, f"Unknown {label} ID: {case_id!r}")
        require(case_id not in found, f"Duplicate {label} ID: {case_id!r}")
        found[case_id] = {key: value for key, value in receipt.items() if key != "id"}
    require(set(found) == expected,
            f"Missing {label} observations: {sorted(expected - set(found))[:10]}; "
            f"got {len(found)}, expected {len(expected)}")
    return found


def compare_fixture(dafny, scratch, stem, fixture, vectors):
    source = ROOT / "examples" / (stem + ".dfy")
    output = scratch / (stem + ".ex")
    run([sys.executable, ROOT / "tools/compile.py", source, "--output", output])
    oracle_stem = scratch / (stem + "Oracle")
    run([dafny, "build", "--target", "py", "--output", oracle_stem,
         "--optimize-erasable-datatype-wrapper:false", "--analyze-proofs",
         "--enforce-determinism", "--verify-included-files", source])
    payload = wire_requests(vectors)
    official = receipts(run([sys.executable, TESTS / "oracle_bridge.py",
                              str(oracle_stem) + "-py", fixture], data=payload), vectors, "Python")
    native = receipts(run(["elixir", "-r", output, TESTS / "native_bridge.exs"], data=payload), vectors, "Elixir")
    for case in vectors:
        case_id = case["id"]
        require(same(native[case_id], official[case_id]),
                f"Backend disagreement for {case_id}:\nPython={official[case_id]!r}\nElixir={native[case_id]!r}")
        field = "steps" if case.get("kind") == "checkpoint" else "value"
        require(set(native[case_id]) == {field}, f"Wrong observation shape for {case_id}: {native[case_id]!r}")
        if "expected" in case:
            require(same(official[case_id][field], case["expected"]),
                    f"Independent fixture contract failed for {case_id}:\n"
                    f"expected={case['expected']!r}\nobserved={official[case_id][field]!r}")
    return output, native


def check_arithmetic(vectors, observed):
    count = 0
    for case in vectors:
        if case["function"] != "Arithmetic":
            continue
        a, b = case["args"]
        addition, subtraction, product, quotient, remainder, negative = observed[case["id"]]["value"]["seq"]
        require(a == b * quotient + remainder, f"Euclidean reconstruction failed: {a}, {b}")
        require(0 <= remainder < abs(b), f"Euclidean remainder range failed: {a}, {b}")
        require((addition, subtraction, product, negative) == (a + b, a - b, a * b, -a),
                f"Independent arithmetic boundary failure: {a}, {b}")
        count += 1
    require(count == 110, f"Missing arithmetic boundaries: {count} != 110")
    return count


def check_checkpoints(vectors, observed):
    outcomes = set()
    accepted = 0
    for case in vectors:
        original = case["args"][0]
        steps = observed[case["id"]]["steps"]
        require(len(steps) == 2, f"Wrong checkpoint step count: {case['id']}")
        first_state = None
        for index, step in enumerate(steps):
            require(step["tag"] == "CheckpointResume.Result.Result" and len(step["fields"]) == 3,
                    f"Malformed full result for {case['id']}: {step!r}")
            state, outcome, facts = step["fields"]
            name = outcome["tag"].removeprefix("CheckpointResume.Outcome.")
            if name == "Rejected":
                outcomes.add(outcome["fields"][0]["tag"].removeprefix("CheckpointResume.Reason."))
            elif name == "OutOfScope":
                outcomes.add((name, outcome["fields"][0]["tag"].removeprefix("CheckpointResume.Safety.")))
            else:
                require(name == "Accepted", f"Unknown checkpoint outcome: {name}")
                outcomes.add(name)
                accepted += 1
            before = original if index == 0 else first_state
            require(same(state["fields"][5:], before["fields"][5:]),
                    f"Work/capacity/effects changed: {case['id']}")
            if name == "Accepted":
                expected = json.loads(json.dumps(before))
                expected["fields"][0] += 1
                expected["fields"][4] = adt("CheckpointResume.Projection.Resumed")
                require(same(state, expected) and same(facts, seq([before["fields"][0] + 1])),
                        f"Wrong accepted full state/facts: {case['id']}")
                require(index == 0, f"Consumed state accepted again: {case['id']}")
            else:
                require(same(state, before) and same(facts, seq([])), f"Rejected state changed: {case['id']}")
            if index == 0:
                first_state = state
        require(same(steps[1]["fields"][0], first_state) and same(steps[1]["fields"][2], seq([])),
                f"Repeated attempt was not inert: {case['id']}")
    required = {"Accepted", "ClaimMissing", "StaleOwner", "StaleGeneration", "CheckpointMissing",
                "CheckpointMismatch", "ClaimMismatch", "StaleCursor", "SafetyMismatch", "ClaimExpired",
                "PostLockExpired", "AlreadyResumed", ("OutOfScope", "Idempotent"), ("OutOfScope", "Ambiguous")}
    require(outcomes == required, f"Wrong checkpoint outcome coverage: missing={required - outcomes}, extra={outcomes - required}")
    require(accepted > 0, "No accepted checkpoint exercised")
    return len(outcomes), accepted


def runtime_vectors():
    invalid = [
        ("int_div", [1, 0]), ("int_mod", [-1, 0]),
        ("int_div", [True, 2]), ("int_mod", [1, False]),
        ("seq_index", [seq([]), 0]), ("seq_index", [seq([1]), -1]),
        ("seq_index", [seq([1]), 1]), ("seq_index", [seq([1]), True]),
        ("seq_update", [seq([]), 0, 9]), ("seq_update", [seq([1]), -1, 9]),
        ("seq_update", [seq([1]), 1, 9]), ("seq_update", [seq([1]), False, 9]),
        ("seq_slice", [seq([1, 2]), -1, 1]), ("seq_slice", [seq([1, 2]), 2, 1]),
        ("seq_slice", [seq([1, 2]), 0, 3]), ("seq_slice", [seq([]), 0, 1]),
        ("seq_slice", [seq([1]), False, 1]), ("seq_length", [7]),
        ("seq_index", [7, 0]), ("seq_slice", [7, 0, 0]),
        ("seq_concat", [seq([]), 7]), ("seq_contains", [7, 1]),
    ]
    vectors = [{"id": f"runtime-error-{index:02d}", "kind": "runtime", "function": function,
                "args": args, "expected": {"error": True, "class": "ArgumentError"}}
               for index, (function, args) in enumerate(invalid)]
    for index, (xs, needle, expected) in enumerate([
            ([1], True, False), ([True], 1, False), ([True], True, True), ([1], 1, True)]):
        vectors.append({"id": f"runtime-strict-{index}", "kind": "runtime", "function": "seq_contains",
                        "args": [seq(xs), needle], "expected": {"value": expected}})
    require(len(vectors) == 26, "Runtime test matrix changed")
    return vectors


def check_runtime(output):
    vectors = runtime_vectors()
    observed = receipts(run(["elixir", "-r", output, TESTS / "native_bridge.exs"],
                            data=wire_requests(vectors)), vectors, "runtime")
    for case in vectors:
        require(same(observed[case["id"]], case["expected"]),
                f"Wrong runtime behavior: {case['id']}: {observed[case['id']]!r}")
    return len(vectors)


UNSUPPORTED = {
    "set": "function F(s: set<int>): bool { 0 in s }\n",
    "map": "function F(m: map<int, int>): nat { |m| }\n",
    "multiset": "function F(m: multiset<int>): nat { |m| }\n",
    "string": 'function F(): string { "not supported" }\n',
    "char": "function F(): char { 'x' }\n",
    "real": "function F(x: real): real { x + 1.0 }\n",
    "bitvector": "function F(x: bv8): bv8 { x }\n",
    "method": "method F() {}\n",
    "class": "class HeapObject { var value: int constructor() { value := 0; } }\n",
    "array": "function F(xs: array<int>): int reads xs { xs.Length }\n",
    "coinduction": "codatatype Stream = More(head: int, tail: Stream)\n",
    "subset": "type NonZero = x: int | x != 0 witness 1\nfunction F(x: NonZero): int { x }\n",
    "tuple": "function F(x: int): (int, int) { (x, x) }\n",
}


def negative_cases(scratch):
    result = [(name, source, "unsupported") for name, source in UNSUPPORTED.items()]
    result += [
        ("syntax", "function Broken(: int {\n", "syntax"),
        ("resolution", "function Broken(x: int): int { unknown_name }\n", "resolution"),
        ("postcondition", "function Broken(x: int): int ensures Broken(x) > x { x }\n", "proof"),
        ("nondeterministic", "method Choose() { var x :| x == 0; }\n", "nondeterministic"),
        ("verify-false", "function {:verify false} Broken(x: int): int ensures Broken(x) > x { x }\n", "trust"),
        ("axiom", "lemma Unsound() ensures false { assume {:axiom} false; }\n", "trust"),
        ("extern", "function {:extern} Foreign(x: int): int { x }\n", "trust"),
        ("ghost-read", "datatype ProofOnly = C(ghost value: int)\nfunction F(x: ProofOnly): int { x.value }\n", "ghost"),
        ("native", 'newtype {:nativeType "byte"} Byte = x: int | 0 <= x < 256 witness 0\n', "native"),
    ]
    trust = scratch / "IncludedTrust.dfy"
    trust.write_text("module IncludedTrust { function {:verify false} F(x: int): int ensures F(x) > x { x } }\n")
    result += [
        ("include-trust-escape", f'include "{trust}"\nfunction Local(x: int): int {{ x }}\n', "trust"),
    ]
    pilot = (ROOT / "examples/CheckpointResume.dfy").read_text()
    mutations = {
        "resume-twice": ("else if s.checkpoint == Resumed then Reject(s, AlreadyResumed)",
                         "else if false then Reject(s, AlreadyResumed)"),
        "ignore-fingerprint": ("i.record.value.fingerprint != i.request.fingerprint then Reject",
                               "false then Reject"),
        "ignore-post-lock": ("else if !i.claim.value.postLockAdmitted then Reject",
                             "else if false then Reject"),
    }
    for name, (old, new) in mutations.items():
        require(pilot.count(old) == 1, f"Mutation no longer identifies exactly one expression: {name}")
        result.append((name, pilot.replace(old, new, 1), "proof"))
    return result


def check_negative(scratch):
    count = 0
    for name, source, category in negative_cases(scratch):
        path = scratch / ("negative-" + name + ".dfy")
        path.write_text(source)
        output = scratch / ("negative-" + name + ".ex")
        command = [sys.executable, ROOT / "tools/compile.py", path, "--output", output]
        result = run(command, check=False)
        diagnostic = result.stdout + result.stderr
        require(result.returncode != 0, f"Invalid source compiled: {name}")
        require(not output.exists(), f"Failed compilation published new output: {name}")
        require("traceback" not in diagnostic.lower(), f"Uncaught exception instead of diagnostic: {name}\n{diagnostic}")
        require(LOCATION.search(diagnostic), f"Failure lacks source location: {name}\n{diagnostic}")
        if category == "unsupported":
            require("unsupported" in diagnostic.lower() and not PROOF_FAILURE.search(diagnostic)
                    and not FRONTEND_FAILURE.search(diagnostic),
                    f"Expected backend unsupported diagnostic, not frontend/proof failure: {name}\n{diagnostic}")
        elif category == "proof":
            require(PROOF_FAILURE.search(diagnostic) and not FRONTEND_FAILURE.search(diagnostic),
                    f"Expected actual postcondition/assertion failure: {name}\n{diagnostic}")
        elif category == "syntax":
            require(re.search(r"parse|syntax|invalid|expected", diagnostic, re.I),
                    f"Expected parser diagnostic: {name}\n{diagnostic}")
            require("unsupported" not in diagnostic.lower(), f"Syntax incorrectly classified as unsupported: {diagnostic}")
        elif category == "resolution":
            require("unresolved identifier" in diagnostic.lower() or "unknown_name" in diagnostic,
                    f"Expected resolution diagnostic: {diagnostic}")
            require("unsupported" not in diagnostic.lower(), f"Resolution incorrectly classified as unsupported: {diagnostic}")
        elif category == "nondeterministic":
            require(re.search(r"Error:.*(?:determin|unsupported)", diagnostic, re.I)
                    and not PROOF_FAILURE.search(diagnostic),
                    f"Expected nondeterminism or unsupported diagnostic: {diagnostic}")
        elif category == "native":
            require(re.search(r"Error:.*nativeType.*supported.*compilation target", diagnostic, re.I)
                    and not PROOF_FAILURE.search(diagnostic),
                    f"Expected target-native-type capability rejection: {diagnostic}")
        elif category == "ghost":
            require(re.search(r"ghost.*(specification|runtime|compiled)|specification.*ghost", diagnostic, re.I)
                    and not PROOF_FAILURE.search(diagnostic),
                    f"Expected ghost/runtime boundary rejection: {diagnostic}")
        else:
            require(re.search(r"unsupported|audit|trust|findings", diagnostic, re.I)
                    and not FRONTEND_FAILURE.search(diagnostic),
                    f"Trust escape was not rejected for a supported reason: {diagnostic}")
        count += 1

    # Publication must preserve real, previously runnable output, not just avoid
    # creating an absent file. Exercise compiler, parser, and proof failures.
    good = scratch / "Preserved.dfy"
    good.write_text("function Preserved(x: int): int ensures Preserved(x) == x + 1 { x + 1 }\n")
    output = scratch / "preserved.ex"
    run([sys.executable, ROOT / "tools/compile.py", good, "--output", output])
    original = output.read_bytes()
    probe = ["elixir", "-r", output, "-e", "IO.puts(DafnyElixir.Default.df_Preserved(41))"]
    require(run(probe).stdout.strip() == "42", "Pre-existing output is not runnable")
    for name in ("set", "syntax", "postcondition"):
        path = scratch / ("negative-" + name + ".dfy")
        result = run([sys.executable, ROOT / "tools/compile.py", path, "--output", output], check=False)
        require(result.returncode != 0 and output.read_bytes() == original,
                f"Failed compilation modified pre-existing output: {name}")
        require(run(probe).stdout.strip() == "42", f"Preserved output stopped working after {name}")
        count += 1
    # Even direct plugin invocation must not turn --no-verify into a successful
    # export of the already-rejected false-postcondition program.
    result = run([
        Path(os.environ["DAFNY_HOME"]) / "dafny", "build", "--target", "ex",
        "--plugin", ROOT / "src/DafnyElixir/bin/Release/net8.0/DafnyElixir.dll",
        "--no-verify", "--spill-translation", "--output", scratch / "unverified",
        scratch / "negative-postcondition.dfy",
    ], check=False)
    diagnostic = result.stdout + result.stderr
    require(result.returncode != 0 and LOCATION.search(diagnostic)
            and "unsupported" in diagnostic.lower()
            and not FRONTEND_FAILURE.search(diagnostic) and not PROOF_FAILURE.search(diagnostic),
            f"Unverified plugin invocation did not fail closed: {diagnostic}")
    count += 1
    return count


def main():
    require(os.environ.get("DAFNY_HOME"), "Set DAFNY_HOME to the pinned Dafny 4.11.0 bundle directory")
    dafny = Path(os.environ["DAFNY_HOME"]) / "dafny"
    require(dafny.is_file(), f"No Dafny executable at {dafny}")
    require(shutil.which("elixir"), "Elixir 1.18 / OTP 28 must be on PATH")
    version = run([dafny, "--version"]).stdout.strip()
    require(version.split("+")[0] == VERSION, f"Expected Dafny {VERSION}, got {version!r}")
    run([sys.executable, ROOT / "tools/build_backend.py"])
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-check-") as directory:
        scratch = Path(directory)
        matrix = matrix_vectors()
        matrix_output, arithmetic_observed = compare_fixture(dafny, scratch, "BehavioralMatrix", "matrix", matrix)
        arithmetic_count = check_arithmetic(matrix, arithmetic_observed)
        print(f"Behavioral matrix: {len(matrix)} exact Python/Elixir comparisons; {arithmetic_count} independent Euclidean boundaries")
        checkpoints = checkpoint_vectors()
        checkpoints += targeted_checkpoints()
        _, checkpoint_observed = compare_fixture(dafny, scratch, "CheckpointResume", "checkpoint", checkpoints)
        outcomes, accepted = check_checkpoints(checkpoints, checkpoint_observed)
        print(f"Checkpoint proof-to-native pilot: {len(checkpoints)} inputs, {len(checkpoints) * 2} full state/outcome/facts comparisons; "
              f"{outcomes} outcomes; {accepted} accepted first attempts, zero accepted repeats")
        runtime_count = check_runtime(matrix_output)
        print(f"Runtime domain/strict-equality tests: {runtime_count}")
        negative_count = check_negative(scratch)
        print(f"Negative proof/compiler/publication tests: {negative_count}")
        comparisons = len(matrix) + len(checkpoints) * 2
        print(f"Base gate: {comparisons} native/oracle comparisons + {runtime_count + negative_count} runtime/negative tests")
        run_advanced(scratch, dafny)
        run_sequences(scratch, dafny)
        run_slices(scratch)
        run_scalar_traversal(scratch, dafny)
        run_filters(scratch, dafny)
        run_stateful(scratch, dafny)
        run_factory_apply(scratch, dafny)
        run_datatype_collectors(scratch, dafny)
        run_projects(scratch)
        print("PASS: base, staged AST/module/function/native integration, sequence/datatype collectors, factory application and paired-project checks")
        print("Verified source contracts and finite translation evidence; not compiler or database/I/O proofs.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error))
