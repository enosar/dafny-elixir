"""Independent ordered ledger specification and deterministic command streams."""
from itertools import product

from .common import integer


def expected(value):
    error = {"status": "error", "reason": "invalid_ledger_commands"}
    if (not isinstance(value, dict)
            or not all(key in value for key in ("balance", "frozen", "commands"))
            or not integer(value["balance"]) or value["balance"] < 0
            or type(value["frozen"]) is not bool
            or not isinstance(value["commands"], list)):
        return error

    for command in value["commands"]:
        if (not isinstance(command, dict)
                or "op" not in command or "amount" not in command
                or command["op"] not in ("credit", "debit", "freeze", "unfreeze")
                or not integer(command["amount"]) or command["amount"] < 0
                or (command["op"] in ("freeze", "unfreeze") and command["amount"] != 0)):
            return error

    balance, frozen = value["balance"], value["frozen"]
    accepted, reasons, snapshots = [], [], []
    for command in value["commands"]:
        operation, amount = command["op"], command["amount"]
        reason = "ok"
        if operation == "freeze":
            frozen = True
        elif operation == "unfreeze":
            frozen = False
        elif frozen:
            reason = "frozen"
        elif operation == "credit":
            balance += amount
        elif amount > balance:
            reason = "insufficient"
        else:
            balance -= amount
        accepted.append(reason == "ok")
        reasons.append(reason)
        snapshots.append([balance, frozen])
    return {"status": "ok", "balance": balance, "frozen": frozen,
            "accepted": accepted, "reasons": reasons, "snapshots": snapshots}


def _commands(specification):
    return [{"op": operation, "amount": amount} for operation, amount in specification]


def inputs():
    alphabet = (("credit", 0), ("credit", 2), ("debit", 0), ("debit", 2),
                ("freeze", 0), ("unfreeze", 0))
    for balance, frozen in product((0, 1), (False, True)):
        for size in range(4):
            for commands in product(alphabet, repeat=size):
                yield {"balance": balance, "frozen": frozen, "commands": _commands(commands)}
    for balance, frozen in product((2, 3), (False, True)):
        for commands in product(alphabet, repeat=2):
            yield {"balance": balance, "frozen": frozen, "commands": _commands(commands)}

    # The same long stream is exercised unfrozen, frozen, funded and unfunded.
    cycle = (("debit", 4), ("credit", 3), ("freeze", 0), ("credit", 100),
             ("debit", 0), ("freeze", 0), ("unfreeze", 0), ("debit", 2),
             ("credit", 1), ("unfreeze", 0))
    for balance, frozen, repeats in product((0, 5, 10**90), (False, True), (4, 13)):
        yield {"balance": balance, "frozen": frozen, "commands": _commands(cycle * repeats)}

    for huge in (10**70, 2**257 + 13, 10**120):
        for frozen in (False, True):
            yield {"balance": huge, "frozen": frozen, "commands": _commands((
                ("debit", huge + 1), ("unfreeze", 0), ("credit", huge),
                ("debit", 2 * huge), ("debit", 0), ("freeze", 0),
                ("credit", 0), ("unfreeze", 0), ("credit", huge + 1)))}

    yield {"balance": 0, "frozen": False, "commands": [
        {"op": "credit", "amount": 7, "ignored": False},
        {"op": "debit", "amount": 7}], "ignored": {"any": "value"}}
    yield {"balance": 0, "frozen": True, "commands": [], "ignored": True}

    yield from (None, False, [], 17, "ledger", {}, {"balance": 0},
                {"balance": 0, "frozen": False}, {"frozen": False, "commands": []})
    for bad in (-1, True, 0.0, "0", None, [], {}):
        yield {"balance": bad, "frozen": False, "commands": []}
    for bad in (0, 1, "false", None, [], {}):
        yield {"balance": 0, "frozen": bad, "commands": []}
    for bad in (None, False, 0, "commands", {}):
        yield {"balance": 0, "frozen": False, "commands": bad}

    malformed = (None, False, 0, [], {}, {"op": "credit"}, {"amount": 0},
                 {"op": "unknown", "amount": 0}, {"op": [], "amount": 0},
                 {"op": False, "amount": 0})
    for bad in malformed:
        yield {"balance": 2, "frozen": False, "commands": [
            {"op": "credit", "amount": 100}, bad, {"op": "debit", "amount": 1}]}
    for operation in ("credit", "debit", "freeze", "unfreeze"):
        for amount in (-1, True, 0.0, "0", None, [], {}):
            yield {"balance": 2, "frozen": False,
                   "commands": [{"op": operation, "amount": amount}]}
    for operation in ("freeze", "unfreeze"):
        for amount in (1, 10**90):
            yield {"balance": 2, "frozen": False,
                   "commands": [{"op": operation, "amount": amount}]}
