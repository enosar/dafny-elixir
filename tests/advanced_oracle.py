"""Call only fixture-defined entrypoints in official Dafny Python output."""
import importlib
import inspect
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(sys.argv[1])))
runtime = importlib.import_module("_dafny")
modules = {name: importlib.import_module(name) for name in ("Advanced", "Additional", "module_")}


def encode(value):
    if type(value) in (int, bool):
        return value
    if isinstance(value, runtime.Seq):
        return [encode(item) for item in value]
    raise TypeError(f"Unexpected official oracle result: {type(value)!r}")


for line in sys.stdin:
    request = json.loads(line)
    name = "module_" if request["module"] == "$default" else request["module"]
    function = getattr(modules[name].default__, request["function"])
    descriptors = [lambda: None for name in inspect.signature(function).parameters if name.startswith("default_")]
    value = function(*descriptors, *request["args"])
    print(json.dumps({"id": request["id"], "value": encode(value)}, separators=(",", ":")))
