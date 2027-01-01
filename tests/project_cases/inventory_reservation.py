"""Independent inventory interpreter and deterministic ordered command cases."""

from itertools import product

from .common import integer


OPERATIONS = ("reserve", "release", "ship")
ERROR = {"status": "error", "reason": "invalid_inventory_reservation"}


def expected(value):
    if (not isinstance(value, dict) or "stock" not in value
            or not integer(value["stock"]) or value["stock"] < 0
            or not isinstance(value.get("commands"), list)):
        return dict(ERROR)

    for command in value["commands"]:
        if (not isinstance(command, dict) or command.get("op") not in OPERATIONS
                or "quantity" not in command or not integer(command["quantity"])
                or command["quantity"] < 0):
            return dict(ERROR)

    available, reserved, shipped = value["stock"], 0, 0
    accepted, snapshots = [], []
    for command in value["commands"]:
        operation, quantity = command["op"], command["quantity"]
        if operation == "reserve":
            success = quantity <= available
            if success:
                available -= quantity
                reserved += quantity
        else:
            success = quantity <= reserved
            if success:
                reserved -= quantity
                if operation == "release":
                    available += quantity
                else:
                    shipped += quantity
        accepted.append(success)
        snapshots.append([available, reserved, shipped])

    return {"status": "ok", "available": available, "reserved": reserved,
            "shipped": shipped, "accepted": accepted, "snapshots": snapshots}


def request(stock, commands):
    return {"stock": stock,
            "commands": [{"op": operation, "quantity": quantity}
                         for operation, quantity in commands]}


def inputs():
    alphabet = tuple(product(OPERATIONS, range(3)))
    for stock in range(3):
        for size in range(3):
            for commands in product(alphabet, repeat=size):
                yield request(stock, commands)

    # Exhaust all length-three operation orderings, including zero commands.
    binary_quantities = tuple(product(OPERATIONS, range(2)))
    for stock in range(3):
        for commands in product(binary_quantities, repeat=3):
            yield request(stock, commands)

    # Different stock and quantity boundaries from the exhaustive domain above.
    positive_quantities = tuple(product(OPERATIONS, (1, 2, 3)))
    for stock in (3, 4):
        for commands in product(positive_quantities, repeat=2):
            yield request(stock, commands)

    for size in (20, 100, 250):
        commands = [(OPERATIONS[index % 3], (index * 7 + index // 3) % 9)
                    for index in range(size)]
        for stock in (0, 1, 7, 10**80):
            yield request(stock, commands)

    huge = 10**100
    for stock in (huge, huge + 1):
        yield request(stock, [])
        yield request(stock, [("reserve", stock), ("ship", stock),
                              ("release", 1), ("reserve", 1), ("ship", 0)])
        yield request(stock, [("reserve", stock - 1), ("release", stock - 2),
                              ("reserve", 1), ("ship", 2)])
        yield request(stock, [("reserve", stock + 1), ("reserve", stock),
                              ("ship", stock + 1), ("release", stock),
                              ("ship", stock), ("reserve", stock), ("ship", stock)])

    yield {"stock": 5, "commands": [
        {"op": "reserve", "quantity": 3, "ignored": False},
        {"op": "ship", "quantity": 1},
        {"op": "release", "quantity": 2}], "ignored": ["metadata"]}

    yield from (None, False, True, [], 17, "inventory", {}, {"stock": 1}, {"commands": []})
    for stock in (None, False, True, -1, 1.0, "1", [], {}):
        yield {"stock": stock, "commands": []}
    for commands in (None, False, True, 1, "", {}):
        yield {"stock": 1, "commands": commands}
    for command in (None, False, 1, "reserve", [], {},
                    {"op": "reserve"}, {"quantity": 1}):
        yield {"stock": 1, "commands": [command]}
    for operation in (None, False, True, 0, "", "Reserve", "allocate", [], {}):
        yield {"stock": 1, "commands": [{"op": operation, "quantity": 0}]}
    for quantity in (None, False, True, -1, 1.0, "1", [], {}):
        for operation in OPERATIONS:
            yield {"stock": 1, "commands": [
                {"op": "reserve", "quantity": 1},
                {"op": operation, "quantity": quantity}]}
