"""Independent access-policy oracle and exhaustive finite policy combinations."""
from itertools import product


ROLES = ("viewer", "operator", "admin")
COMMANDS = ("read", "write", "delete")
KEYS = ("role", "enabled", "owner", "resource_locked", "commands")
GRANTS = {
    "viewer": ("read",),
    "operator": ("read", "write"),
    "admin": ("read", "write", "delete"),
}


def expected(value):
    invalid = {"status": "error", "reason": "invalid_access_policy"}
    if not isinstance(value, dict) or any(key not in value for key in KEYS):
        return invalid
    role = value["role"]
    commands = value["commands"]
    if (type(role) is not str or role not in ROLES
            or any(type(value[key]) is not bool
                   for key in ("enabled", "owner", "resource_locked"))
            or type(commands) is not list
            or any(type(command) is not str or command not in COMMANDS
                   for command in commands)):
        return invalid

    role_allowed = [command in GRANTS[role] for command in commands]
    account_allowed = [value["enabled"] and grant for grant in role_allowed]
    allowed = [account and (not value["resource_locked"] or value["owner"] or command == "read")
               for account, command in zip(account_allowed, commands)]
    reasons = []
    for command, grant, permit in zip(commands, role_allowed, allowed):
        if not value["enabled"]:
            reasons.append("disabled")
        elif not grant:
            reasons.append("role")
        elif not permit:
            reasons.append("locked")
        else:
            reasons.append("ok")
    return {"status": "ok", "role_allowed": role_allowed,
            "account_allowed": account_allowed, "allowed": allowed, "reasons": reasons}


def inputs():
    # Every ordering through length three for all 24 complete policy states.
    for role, enabled, owner, locked in product(ROLES, (False, True), (False, True), (False, True)):
        policy = {"role": role, "enabled": enabled, "owner": owner, "resource_locked": locked}
        for length in range(4):
            for commands in product(COMMANDS, repeat=length):
                yield {**policy, "commands": list(commands)}
        # Long histories, including repeated denials followed by successful reads.
        for commands in (["delete", "write", "read"] * 120,
                         ["read"] * 257, ["write"] * 257, ["delete"] * 257):
            yield {**policy, "commands": commands}

    base = {"role": "operator", "enabled": True, "owner": False,
            "resource_locked": False, "commands": ["write", "delete", "read"]}
    yield {**base, "ignored": {"large": 10**100, "commands": ["unknown"]}}
    yield from (None, False, [], 1, "access_policy", {})
    for key in KEYS:
        yield {name: value for name, value in base.items() if name != key}
    invalid_values = {
        "role": (None, False, 0, [], {}, "", "superuser", "Admin"),
        "enabled": (None, 0, 1, 10**100, "true", "false", [], {}),
        "owner": (None, 0, 1, -(10**100), "true", "false", [], {}),
        "resource_locked": (None, 0, 1, 10**100, "true", "false", [], {}),
        "commands": (None, False, 0, "read", {}, ["read", 1], ["read", True],
                     ["unknown"], ["Read"], [None], [[]], [{}]),
    }
    for key, replacements in invalid_values.items():
        for replacement in replacements:
            yield {**base, key: replacement}
