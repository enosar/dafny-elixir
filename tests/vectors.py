"""Typed deterministic partitions and independent expected fixture observations."""
from copy import deepcopy
import itertools


def adt(tag, *fields):
    return {"tag": tag, "fields": list(fields)}


def seq(values):
    return {"seq": list(values)}


def matrix_vectors():
    cases = []

    def add(function, args, expected, module="Matrix"):
        cases.append({"id": f"matrix-{len(cases):04d}-{function}", "module": module,
                      "function": function, "args": args, "expected": expected})

    values = (-(2**100), -(2**63), -17, -7, -1, 0, 1, 7, 17, 2**63, 2**100)
    for a, b in itertools.product(values, repeat=2):
        add("Compare", [a, b], seq([a == b, a != b, a < b, a <= b, a > b, a >= b]))
        add("Maximum", [a, b], max(a, b))
        if b:
            remainder = a % abs(b)
            quotient = (a - remainder) // b
            add("Arithmetic", [a, b], seq([a + b, a - b, a * b, quotient, remainder, -a]))
    for x in values:
        add("Absolute", [x], abs(x))
        add("Shadow", [x, x + 1, -x, 3], 5 * x + 6)
        add("Qualified", [x], x + 17)
        add("Offset", [x], x + 17, "Qualification.Inner")
        add("DefaultIdentity", [x], x, "$default")
        add("BoxInt", [x], adt("Matrix.Box.Box", x))
        add("Echo", [x], x)
        add("Unbox", [adt("Matrix.Box.Box", x)], x)
        add("EvidenceOf", [x], adt("Matrix.Evidence.Evidence", x))
        positive = x != 0 and ((10 - 10 % abs(x)) // x) > 0
        add("Lazy", [x], seq([x == 0 or positive, x != 0 and positive,
                              x == 0 or positive, x == 0 or positive, x == 0 or positive]))
    for a, b in itertools.product((False, True), repeat=2):
        add("Logic", [a, b], seq([a and b, a or b, not a or b, not b or a, a == b, not a]))
    for value in (False, True):
        add("BoxBool", [value], adt("Matrix.Box.Box", value))
        add("Echo", [value], value)
        add("Unbox", [adt("Matrix.Box.Box", value)], value)
    for n in range(21):
        add("Sum", [n], n * (n + 1) // 2)

    leaf = lambda value: adt("Matrix.Tree.Leaf", value)
    branch = lambda left, right: adt("Matrix.Tree.Branch", left, right)
    tree_groups = [
        [leaf(0), leaf(2**100), branch(leaf(0), leaf(-7)),
         branch(branch(leaf(1), leaf(2)), leaf(3))],
        [leaf(False), leaf(True), branch(leaf(False), leaf(True))],
    ]

    def mirror(tree):
        if tree["tag"].endswith(".Leaf"):
            return tree
        left, right = tree["fields"]
        return branch(mirror(right), mirror(left))

    for trees in tree_groups:
        for tree in trees:
            add("Mirror", [tree], mirror(tree))
        for a, b in itertools.product(trees, repeat=2):
            add("TreeEqual", [a, b], a == b)
    sequence_groups = [
        [[], [0], [-7, 0, 7], [2**100, -(2**100), 2**100]],
        [[False, True]],
        [[leaf(0), branch(leaf(1), leaf(2))]],
    ]
    for group, candidates in zip(sequence_groups,
                                 [[-(2**100), 0, 2**100, 999], [False, True],
                                  [leaf(0), leaf(999)]], strict=True):
        for xs, ys in itertools.product(group, repeat=2):
            add("SeqEqual", [seq(xs), seq(ys)], xs == ys)
            add("Concat", [seq(xs), seq(ys)], seq(xs + ys))
        for xs in group:
            add("Length", [seq(xs)], len(xs))
            add("Echo", [seq(xs)], seq(xs))
            for i, value in enumerate(xs):
                add("Index", [seq(xs), i], value)
                replacement = candidates[-1]
                add("Update", [seq(xs), i, replacement], seq(xs[:i] + [replacement] + xs[i + 1:]))
            for value in candidates:
                add("Contains", [seq(xs), value], value in xs)
                add("NotContains", [seq(xs), value], value not in xs)
            for lo in range(len(xs) + 1):
                add("Prefix", [seq(xs), lo], seq(xs[:lo]))
                add("Suffix", [seq(xs), lo], seq(xs[lo:]))
                for hi in range(lo, len(xs) + 1):
                    add("Slice", [seq(xs), lo, hi], seq(xs[lo:hi]))
    # A fixed total prevents a dropped generator loop from silently shrinking coverage.
    if len(cases) != 705:
        raise RuntimeError(f"Behavioral fixture count changed: {len(cases)} != 705")
    return cases


def base_checkpoint():
    request = dict(job=1, employee=2, step=4, generation=3, sequence=3,
                   phase="ProviderRecorded", safety="SafeContinue", fingerprint=5, cursor=7)
    return {
        "state": dict(journal=5, cursor=7, sequence=3, generation=3,
                      checkpoint="Committed", work=10, capacity=3, effects=2),
        "input": dict(request=request, node=9, current_generation=3,
                      record=dict(request, owner=9),
                      claim=dict(job=1, employee=2, step=4, owner=9, safety="SafeContinue",
                                 live=True, post=True)),
    }


def checkpoint_partitions():
    # Equality classes for generations plus presence, projection, safety, and admission.
    for sg, rg, cg, projection, claim, record, live, post, safety, cursor in itertools.product(
            range(3), range(3), range(3), ("Committed", "Resumed", "Missing", "Mismatch"),
            (False, True), (False, True), (False, True), (False, True),
            ("SafeContinue", "Idempotent", "Ambiguous"), (0, 7, 8)):
        case = base_checkpoint()
        case["state"].update(generation=sg, checkpoint=projection)
        value = case["input"]
        value["current_generation"] = cg
        phase = "ProviderRecorded" if safety == "SafeContinue" else "Prepared"
        value["request"].update(generation=rg, safety=safety, phase=phase, cursor=cursor)
        value["record"].update(generation=rg, safety=safety, phase=phase)
        value["claim"].update(safety=safety, live=live, post=post)
        if not claim:
            value["claim"] = None
        if not record:
            value["record"] = None
        yield case

    # Isolated and paired mutations exercise ordered-guard precedence.
    faults = [
        (("input", "claim"), None), (("input", "record"), None),
        (("input", "claim", "owner"), 8), (("input", "record", "owner"), 8),
        (("input", "node"), 8), (("input", "current_generation"), 2),
        (("state", "generation"), 2), (("state", "checkpoint"), "Missing"),
        (("state", "checkpoint"), "Mismatch"), (("state", "checkpoint"), "Resumed"),
        (("state", "cursor"), 8), (("state", "sequence"), 4),
        (("input", "request", "cursor"), 0), (("input", "request", "cursor"), 8),
        (("input", "request", "phase"), "Prepared"),
        (("input", "record", "phase"), "Prepared"),
        (("input", "claim", "safety"), "Ambiguous"),
        (("input", "record", "safety"), "Idempotent"),
        (("input", "claim", "live"), False), (("input", "claim", "post"), False),
    ]
    for section in ("request", "record", "claim"):
        for key in ("job", "employee", "step"):
            faults.append((("input", section, key), 99))
    for section in ("request", "record"):
        for key in ("generation", "sequence", "fingerprint", "cursor"):
            faults.append((("input", section, key), 99))
    for size in (1, 2):
        for changes in itertools.combinations(faults, size):
            paths = [path for path, _ in changes]
            if len(paths) != len(set(paths)) or any(
                    a != b and a == b[:len(a)] for a in paths for b in paths):
                continue
            case = base_checkpoint()
            for path, value in changes:
                target = case
                for key in path[:-1]:
                    target = target[key]
                target[path[-1]] = value
            yield case
    for boundary in (0, 1, 2**63 - 1, 2**63, 2**100):
        case = base_checkpoint()
        case["state"].update({key: boundary for key in
                              ("journal", "cursor", "sequence", "generation", "work", "capacity", "effects")})
        case["input"]["current_generation"] = boundary
        for section in ("request", "record"):
            case["input"][section].update(generation=boundary, sequence=boundary,
                                             cursor=boundary, fingerprint=boundary)
        yield case


def checkpoint_wire(case):
    def value(datatype, constructor, *fields):
        return adt("CheckpointResume." + datatype + "." + constructor, *fields)

    def identity(raw):
        return value("Identity", "Identity", raw["job"], raw["employee"], raw["step"])

    def safety(raw):
        return value("Safety", raw["safety"])

    def phase(raw):
        return value("Phase", raw["phase"])

    def optional(raw, datatype, fields):
        return value("Optional", "Absent") if raw is None else value(
            "Optional", "Present", value(datatype, datatype, *fields(raw)))

    state = case["state"]
    raw = case["input"]
    request = raw["request"]
    state_term = value("State", "State", state["journal"], state["cursor"], state["sequence"],
                       state["generation"], value("Projection", state["checkpoint"]),
                       state["work"], state["capacity"], state["effects"])
    request_term = value("Request", "Request", identity(request), request["generation"],
                         request["sequence"], phase(request), safety(request),
                         request["fingerprint"], request["cursor"])
    claim = optional(raw["claim"], "Claim", lambda r: [r["owner"], identity(r), safety(r), r["live"], r["post"]])
    record = optional(raw["record"], "Record", lambda r: [r["owner"], identity(r), r["generation"],
                      r["sequence"], phase(r), safety(r), r["fingerprint"], r["cursor"]])
    return [state_term, value("Input", "Input", request_term, raw["node"], claim, record,
                              raw["current_generation"])]


def checkpoint_vectors():
    return [{"id": f"checkpoint-{index:05d}", "kind": "checkpoint", "args": checkpoint_wire(case)}
            for index, case in enumerate(checkpoint_partitions())]


def targeted_checkpoints():
    """Independent outcomes for single faults, not just agreement between backends."""
    targets = [("accepted", (), None, "Accepted")]
    for name, path, replacement, reason in [
            ("owner", ("input", "claim", "owner"), 8, "StaleOwner"),
            ("generation", ("state", "generation"), 2, "StaleGeneration"),
            ("identity", ("input", "record", "job"), 99, "CheckpointMismatch"),
            ("claim-identity", ("input", "claim", "job"), 99, "ClaimMismatch"),
            ("fingerprint", ("input", "record", "fingerprint"), 99, "CheckpointMismatch"),
            ("durable-cursor", ("input", "record", "cursor"), 99, "CheckpointMismatch"),
            ("cursor", ("input", "request", "cursor"), 99, "StaleCursor"),
            ("live", ("input", "claim", "live"), False, "ClaimExpired"),
            ("post-lock", ("input", "claim", "post"), False, "PostLockExpired")]:
        targets.append((name, path, replacement, reason))
    result = []
    for name, path, replacement, reason in targets:
        case = deepcopy(base_checkpoint())
        if path:
            target = case
            for key in path[:-1]:
                target = target[key]
            target[path[-1]] = replacement
        args = checkpoint_wire(case)
        state = args[0]
        if reason == "Accepted":
            accepted_state = deepcopy(state)
            accepted_state["fields"][0] += 1
            accepted_state["fields"][4] = adt("CheckpointResume.Projection.Resumed")
            expected = [adt("CheckpointResume.Result.Result", accepted_state,
                            adt("CheckpointResume.Outcome.Accepted"), seq([6])),
                        adt("CheckpointResume.Result.Result", accepted_state,
                            adt("CheckpointResume.Outcome.Rejected", adt("CheckpointResume.Reason.AlreadyResumed")), seq([]))]
        else:
            rejected = adt("CheckpointResume.Result.Result", state,
                           adt("CheckpointResume.Outcome.Rejected", adt("CheckpointResume.Reason." + reason)), seq([]))
            expected = [rejected, rejected]
        result.append({"id": "target-" + name, "kind": "checkpoint", "args": args, "expected": expected})
    return result
