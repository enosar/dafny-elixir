"""JSONL adapter for official Dafny Python output, never an independent translator."""
import importlib
import inspect
import json
from pathlib import Path
import sys


# PythonCodeGenerator emits Dt_Ctor subclasses of NamedTuple, with non-ghost
# destructors in constructor order. Generic runtime descriptors, if present,
# precede those destructors. Keep semantic fields explicit rather than guessing
# from __dict__ or Dafny's pretty-printed strings.
CONSTRUCTORS = {
    "Matrix": {
        "Tree.Leaf": 1, "Tree.Branch": 2, "Box.Box": 1, "Evidence.Evidence": 1,
    },
    "CheckpointResume": {
        "Safety.SafeContinue": 0, "Safety.Idempotent": 0, "Safety.Ambiguous": 0,
        "Phase.Prepared": 0, "Phase.ProviderRecorded": 0,
        "Projection.Committed": 0, "Projection.Resumed": 0,
        "Projection.Missing": 0, "Projection.Mismatch": 0,
        "Identity.Identity": 3, "Request.Request": 7, "Record.Record": 8,
        "Claim.Claim": 5, "Optional.Absent": 0, "Optional.Present": 1,
        "Input.Input": 5, "State.State": 8,
        "Reason.ClaimMissing": 0, "Reason.StaleOwner": 0,
        "Reason.StaleGeneration": 0, "Reason.CheckpointMissing": 0,
        "Reason.CheckpointMismatch": 0, "Reason.ClaimMismatch": 0,
        "Reason.StaleCursor": 0, "Reason.SafetyMismatch": 0,
        "Reason.ClaimExpired": 0, "Reason.PostLockExpired": 0,
        "Reason.AlreadyResumed": 0, "Outcome.Accepted": 0,
        "Outcome.Rejected": 1, "Outcome.OutOfScope": 1, "Result.Result": 3,
    },
}


def main():
    generated, fixture = sys.argv[1:]
    sys.path.insert(0, str(Path(generated)))
    runtime = importlib.import_module("_dafny")
    names = ["Matrix", "Qualification_Inner", "module_"] if fixture == "matrix" else ["CheckpointResume"]
    modules = {name: importlib.import_module(name) for name in names}
    by_tag = {}
    by_class = {}
    for module_name in names:
        for suffix, field_count in CONSTRUCTORS.get(module_name, {}).items():
            datatype, constructor = suffix.split(".")
            cls = getattr(modules[module_name], datatype + "_" + constructor)
            tag = module_name + "." + suffix
            by_tag[tag] = (cls, field_count)
            by_class[cls] = (tag, field_count)

    def decode(value):
        if isinstance(value, dict) and set(value) == {"seq"}:
            return runtime.Seq([decode(item) for item in value["seq"]])
        if isinstance(value, dict) and set(value) == {"tag", "fields"}:
            cls, field_count = by_tag[value["tag"]]
            fields = value["fields"]
            if len(fields) != field_count:
                raise ValueError("Wrong constructor arity: " + value["tag"])
            descriptors = [lambda: None] * (len(cls._fields) - field_count)
            return cls(*descriptors, *map(decode, fields))
        if type(value) not in (int, bool):
            raise ValueError("Invalid wire value: " + repr(value))
        return value

    def encode(value):
        if type(value) in (int, bool):
            return value
        if type(value) in by_class:
            tag, count = by_class[type(value)]
            fields = list(value)[len(value) - count:] if count else []
            return {"tag": tag, "fields": list(map(encode, fields))}
        if isinstance(value, runtime.Seq):
            return {"seq": list(map(encode, value))}
        raise ValueError("Unexpected oracle representation: " + repr(type(value)))

    for line in sys.stdin:
        request = json.loads(line)
        args = list(map(decode, request["args"]))
        if request.get("kind") == "checkpoint":
            decide = modules["CheckpointResume"].default__.Decide
            first = decide(*args)
            second = decide(first.state, args[1])
            receipt = {"steps": [encode(first), encode(second)]}
        else:
            module_name = "module_" if request["module"] == "$default" else request["module"].replace(".", "_")
            function = getattr(modules[module_name].default__, request["function"])
            descriptors = [lambda: None for name in inspect.signature(function).parameters if name.startswith("default_")]
            receipt = {"value": encode(function(*descriptors, *args))}
        print(json.dumps(dict(receipt, id=request["id"]), separators=(",", ":")))


if __name__ == "__main__":
    main()
