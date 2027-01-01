"""Seeded, JSON-native workloads; expected results belong to the existing oracles.

Each domain contributes 96 bounded random candidates plus explicit boundary,
ordering and malformed-domain witnesses. Canonical JSON deduplication preserves
Boolean/integer distinctions. Every call owns its RNG and mutable input values.
Sequential witnesses reach 512 entries; insertion-sort ranking stops at 256.
"""
from __future__ import annotations

import json
from random import Random


_HUGE = 10**511 + 17  # 512 decimal digits, below Python's integer-string limit.
_RANDOM_CASES = 96
_LENGTHS = (0, 1, 2, 3, 7, 16, 31, 63)
_WRONG_INTEGER = (None, True, 1.0, "1", [], {})
_STATES = ("queued", "running", "succeeded", "failed", "cancelled")
_EVENTS = ("start", "succeed", "fail", "retry", "cancel")


def _natural(rng):
    return rng.getrandbits(rng.choice((3, 8, 16, 63, 127, 511, 1697)))


def _signed(rng):
    return _natural(rng) * rng.choice((-1, 1))


def _commands(specification, field):
    return [{"op": operation, field: amount} for operation, amount in specification]


def _unique(values):
    seen = set()
    for value in values:
        key = json.dumps(value, sort_keys=True, separators=(",", ":"))
        if key not in seen:
            seen.add(key)
            # A consumer may mutate a yielded input without changing subsequent
            # witnesses, module constants, or another stress_inputs() iterator.
            yield json.loads(key)


def _malformed(base, replacements):
    yield from (None, False, [], 17, "malformed", {})
    for key in base:
        yield {name: value for name, value in base.items() if name != key}
    for key, values in replacements.items():
        for value in values:
            yield {**base, key: value}


def _invoice(rng):
    for _ in range(_RANDOM_CASES):
        yield {"unit_price": _natural(rng), "quantity": _natural(rng),
               "discount_bps": rng.choice((0, 1, 3333, 9999, 10_000, rng.randrange(10_001))),
               "tax_bps": rng.choice((0, 1, 3333, 9999, 10_000, rng.randrange(10_001)))}

    # Separate floors differ from combining rates or taxing the gross subtotal.
    for price, quantity, discount, tax in (
            (1, 1, 5000, 10_000), (3, 1, 3333, 5000),
            (10_001, 1, 1, 9999), (9999, 1, 9999, 10_000),
            (101, 3, 3333, 3333), (19, 7, 1250, 8750),
            (0, _HUGE, 9999, 9999), (_HUGE, 0, 1, 1),
            (_HUGE, 1, 0, 10_000), (_HUGE, 1, 10_000, 10_000),
            (_HUGE, _HUGE, 3333, 6667), (_HUGE - 18, 19, 1, 9999),
            (2**63 - 1, 2**63 + 1, 5001, 4999)):
        yield {"unit_price": price, "quantity": quantity,
               "discount_bps": discount, "tax_bps": tax}
    base = {"unit_price": 101, "quantity": 3, "discount_bps": 3333, "tax_bps": 3333}
    yield {**base, "ignored": {"unit_price": False}}
    yield from _malformed(base, {
        "unit_price": (-1, *_WRONG_INTEGER),
        "quantity": (-1, *_WRONG_INTEGER),
        "discount_bps": (-1, 10_001, *_WRONG_INTEGER),
        "tax_bps": (-1, 10_001, *_WRONG_INTEGER),
    })


def _batch(rng):
    for _ in range(_RANDOM_CASES):
        budget = _natural(rng)
        costs = [rng.choice((0, 1, budget, budget + 1, _natural(rng)))
                 for _ in range(rng.choice(_LENGTHS))]
        yield {"budget": budget, "costs": costs}
    for size in (128, 512):
        for budget in (0, 17, _HUGE):
            # Reject oversized entries but continue to affordable and free ones.
            cycle = (budget + 1, 0, 7, 1, budget, 0, 2, 0)
            yield {"budget": budget, "costs": [cycle[i % len(cycle)] for i in range(size)]}
    for costs in ([8, 3, 5, 2, 1, 0], [0, 1, 2, 5, 3, 8],
                  [8, 5, 3, 2, 1, 0], [6, 0, 6, 0, 1], [],
                  [_HUGE + 1, _HUGE - 1, 2, 1, 0]):
        yield {"budget": _HUGE if _HUGE + 1 in costs else 6, "costs": costs}
    base = {"budget": 6, "costs": [8, 3, 0, 2, 1]}
    yield {**base, "ignored": {"costs": "not validated"}}
    yield from _malformed(base, {
        "budget": (-1, *_WRONG_INTEGER),
        "costs": (None, False, 1, "1", {},
                  *([1, bad, 0] for bad in (-1, *_WRONG_INTEGER))),
    })
    yield {"budget": 0, "costs": [0] * 511 + [False]}


def _workflow(rng):
    for _ in range(_RANDOM_CASES):
        maximum = _natural(rng)
        attempt = rng.choice((0, maximum, max(0, maximum - 1), rng.randrange(maximum + 1)))
        yield {"state": rng.choice(_STATES), "event": rng.choice(_EVENTS),
               "attempt": attempt, "max_attempts": maximum}
    # This API evaluates one transition, not a command list. Existing ExUnit
    # covers chains; here capacity/terminal precedence gets huge-counter edges.
    for state, event in (("queued", "start"), ("failed", "retry"),
                         ("succeeded", "start"), ("cancelled", "retry"),
                         ("running", "cancel"), ("failed", "succeed")):
        for attempt, maximum in ((0, 0), (_HUGE - 1, _HUGE), (_HUGE, _HUGE)):
            yield {"state": state, "event": event, "attempt": attempt, "max_attempts": maximum}
    base = {"state": "queued", "event": "start", "attempt": 0, "max_attempts": 2}
    yield {**base, "ignored": ["retry", None]}
    yield from _malformed(base, {
        "state": (None, False, 1, [], {}, "Queued", "unknown"),
        "event": (None, False, 1, [], {}, "Start", "unknown"),
        "attempt": (-1, 3, *_WRONG_INTEGER),
        "max_attempts": (-1, *_WRONG_INTEGER),
    })


def _inventory(rng):
    operations = ("reserve", "release", "ship")
    for _ in range(_RANDOM_CASES):
        stock = _natural(rng)
        commands = [(rng.choice(operations), rng.choice((0, 1, stock, stock + 1, _natural(rng))))
                    for _ in range(rng.choice(_LENGTHS))]
        yield {"stock": stock, "commands": _commands(commands, "quantity")}
    # Each seven-command cycle rejects, reserves, releases, rejects, and ships.
    # Positive starting stock outlasts the full chain, so recovery is not an
    # accidental all-zero suffix after the first shipment.
    for size in (128, 512):
        for stock, step in ((0, 1), (size * 3, 1), (_HUGE, _HUGE // 1024)):
            cycle = (("reserve", stock + 1), ("reserve", 2 * step),
                     ("release", step), ("ship", stock + 1),
                     ("ship", step), ("release", 1), ("ship", 0))
            commands = [cycle[i % len(cycle)] for i in range(size)]
            yield {"stock": stock, "commands": _commands(commands, "quantity")}
    for stock in (0, 1, _HUGE):
        yield {"stock": stock, "commands": []}
        yield {"stock": stock, "commands": _commands((
            ("reserve", stock), ("release", stock), ("ship", 1),
            ("reserve", stock), ("ship", stock), ("release", 1),
            ("reserve", 1), ("ship", 0)), "quantity")}
    base = {"stock": 9, "commands": [{"op": "reserve", "quantity": 3}]}
    yield {**base, "ignored": {"stock": -1}}
    yield {"stock": 9, "commands": [{"op": "reserve", "quantity": 3, "ignored": False}]}
    yield from _malformed(base, {
        "stock": (-1, *_WRONG_INTEGER),
        "commands": (None, False, 1, "reserve", {}),
    })
    malformed = (None, False, [], {}, {"op": "reserve"}, {"quantity": 1},
                 {"op": "Reserve", "quantity": 1}, {"op": [], "quantity": 1},
                 *({"op": op, "quantity": bad}
                   for op in operations for bad in (-1, True, 1.0, "1")))
    for command in malformed:
        yield {"stock": 9, "commands": [
            {"op": "reserve", "quantity": 3}, command, {"op": "release", "quantity": 1}]}
    yield {"stock": 9, "commands": [{"op": "ship", "quantity": 0}] * 511 + [None]}


def _ledger(rng):
    operations = ("credit", "debit", "freeze", "unfreeze")
    for _ in range(_RANDOM_CASES):
        balance = _natural(rng)
        commands = []
        for _ in range(rng.choice(_LENGTHS)):
            operation = rng.choice(operations)
            amount = (0 if operation in ("freeze", "unfreeze") else
                      rng.choice((0, 1, balance, balance + 1, _natural(rng))))
            commands.append((operation, amount))
        yield {"balance": balance, "frozen": rng.choice((False, True)),
               "commands": _commands(commands, "amount")}
    for size in (128, 512):
        for balance, step in ((0, 1), (13, 7), (_HUGE, _HUGE // 1024)):
            # Freeze denial precedes funds; unfreezing restores real positive
            # credits/debits. Oversized debit remains rejected every cycle.
            cycle = (("debit", 2 * _HUGE), ("credit", 3 * step), ("freeze", 0),
                     ("credit", step), ("debit", 2 * _HUGE), ("freeze", 0),
                     ("unfreeze", 0), ("debit", step), ("unfreeze", 0))
            for frozen in (False, True):
                yield {"balance": balance, "frozen": frozen,
                       "commands": _commands((cycle[i % len(cycle)] for i in range(size)), "amount")}
    for frozen in (False, True):
        yield {"balance": _HUGE, "frozen": frozen, "commands": []}
    base = {"balance": 5, "frozen": False, "commands": [{"op": "debit", "amount": 2}]}
    yield {**base, "ignored": {"balance": False}}
    yield {**base, "commands": [{"op": "credit", "amount": 2, "ignored": "metadata"}]}
    yield from _malformed(base, {
        "balance": (-1, *_WRONG_INTEGER),
        "frozen": (None, 0, 1, "false", [], {}),
        "commands": (None, False, 1, "credit", {}),
    })
    malformed = (None, False, [], {}, {"op": "credit"}, {"amount": 1},
                 {"op": "Credit", "amount": 1}, {"op": [], "amount": 1},
                 *({"op": op, "amount": bad}
                   for op in operations for bad in (-1, True, 1.0, "1")),
                 {"op": "freeze", "amount": 1}, {"op": "unfreeze", "amount": _HUGE})
    for command in malformed:
        yield {"balance": 5, "frozen": False, "commands": [
            {"op": "credit", "amount": 2}, command, {"op": "debit", "amount": 1}]}
    yield {"balance": 0, "frozen": True,
           "commands": [{"op": "freeze", "amount": 0}] * 511 + [{"op": "debit", "amount": None}]}


def _retry(rng):
    for _ in range(_RANDOM_CASES):
        base, cap, elapsed = _natural(rng), _natural(rng), _natural(rng)
        deadline = rng.choice((0, elapsed, max(0, elapsed - 1), elapsed + cap, _natural(rng)))
        yield {"base_delay": base, "cap": cap, "max_attempts": rng.randrange(33),
               "elapsed": elapsed, "deadline": deadline,
               "outcomes": [rng.choice((False, True)) for _ in range(rng.choice(_LENGTHS))]}
    # Scheduling is explicitly capped at 32 attempts; only outcomes grow to512.
    for size in (128, 512):
        for success_at in (-1, 0, 31, 32, size - 1):
            outcomes = [False] * size
            if success_at >= 0:
                outcomes[success_at] = True
            yield {"base_delay": 1, "cap": 8, "max_attempts": 32,
                   "elapsed": 3, "deadline": _HUGE, "outcomes": outcomes}
    for base, cap, elapsed, deadline, maximum in (
            (0, _HUGE, _HUGE, _HUGE, 32), (1, 0, _HUGE, _HUGE - 1, 32),
            (1, 8, 0, 14, 32), (1, 8, 0, 15, 32), (1, 8, 0, 16, 32),
            (_HUGE, _HUGE, 0, _HUGE, 32), (_HUGE, _HUGE, 0, _HUGE - 1, 32),
            (2**63, 2**127, 0, 2**95 - 1, 32), (1, 1, 0, 1, 0)):
        yield {"base_delay": base, "cap": cap, "max_attempts": maximum,
               "elapsed": elapsed, "deadline": deadline, "outcomes": [False] * 31 + [True]}
    base = {"base_delay": 1, "cap": 8, "max_attempts": 32,
            "elapsed": 0, "deadline": 255, "outcomes": [False, True]}
    yield {**base, "ignored": {"max_attempts": 512}}
    yield from _malformed(base, {
        "base_delay": (-1, True, 1.0, "1"),
        "cap": (-1, None, [], {}),
        "max_attempts": (-1, 33, _HUGE, True, "32"),
        "elapsed": (-1, True, 1.0, "0"),
        "deadline": (-1, None, [], {}),
        "outcomes": (None, False, 1, "true", {}, [0], [True, 1.0], [False, None]),
    })
    yield {**base, "max_attempts": 0, "outcomes": [True, "unused"]}
    yield {**base, "deadline": 0, "outcomes": [True] * 511 + [0]}


def _telemetry(rng):
    for _ in range(_RANDOM_CASES):
        yield {"values": [_signed(rng) for _ in range(rng.choice(_LENGTHS))],
               "offset": _signed(rng), "scale": rng.choice((0, -1, 1, _signed(rng))),
               "threshold": _natural(rng)}
    for size in (128, 512):
        values = [(-1 if i % 2 else 1) * (i % 17) for i in range(size)]
        for offset, scale, threshold in ((0, 0, 0), (0, 0, 1), (-3, -7, 21), (2, 3, 6)):
            yield {"values": values, "offset": offset, "scale": scale, "threshold": threshold}
    for values, offset, scale, threshold in (
            ([], -_HUGE, -_HUGE, 0), ([-1, 0, 1], 0, -1, 1),
            ([-4, 1, -4, 3], -1, -3, 6), ([-3, -1, 0, 2, 5], 1, -2, 4),
            ([10**255, -(10**255), 0, 10**255 + 1], 0, -(10**255), 10**510),
            ([_HUGE, -_HUGE, 0], -_HUGE, -1, _HUGE),
            ([_HUGE, -_HUGE, 0], 0, 1, _HUGE + 1)):
        yield {"values": values, "offset": offset, "scale": scale, "threshold": threshold}
    base = {"values": [-2, 0, 2], "offset": 1, "scale": -3, "threshold": 3}
    yield {**base, "ignored": {"values": [True]}}
    yield from _malformed(base, {
        "values": (None, False, 1, "1", {},
                   *([1, bad, -1] for bad in _WRONG_INTEGER)),
        "offset": _WRONG_INTEGER,
        "scale": _WRONG_INTEGER,
        "threshold": (-1, *_WRONG_INTEGER),
    })
    yield {**base, "scale": 0, "values": [0] * 511 + [True]}


def _policy(rng):
    roles = ("viewer", "operator", "admin")
    commands = ("read", "write", "delete")
    for _ in range(_RANDOM_CASES):
        yield {"role": rng.choice(roles), "enabled": rng.choice((False, True)),
               "owner": rng.choice((False, True)), "resource_locked": rng.choice((False, True)),
               "commands": [rng.choice(commands) for _ in range(rng.choice((3, 7, 16, 31, 63)))]}
    # Every precedence stage has overlapping denials and readable commands.
    for size in (128, 512):
        for role, enabled, owner, locked in (
                ("viewer", False, False, True), ("viewer", True, False, True),
                ("operator", True, False, True), ("admin", True, False, True),
                ("admin", True, True, True), ("operator", True, False, False)):
            yield {"role": role, "enabled": enabled, "owner": owner, "resource_locked": locked,
                   "commands": [commands[(i * 7 + i // 5) % 3] for i in range(size)]}
    base = {"role": "operator", "enabled": True, "owner": False,
            "resource_locked": True, "commands": ["delete", "write", "read"]}
    yield {**base, "commands": []}
    yield {**base, "ignored": {"role": "superuser", "integer": _HUGE}}
    yield from _malformed(base, {
        "role": (None, False, 1, [], {}, "Admin", "superuser"),
        "enabled": (None, 0, 1, "false", [], {}),
        "owner": (None, 0, 1, "true", [], {}),
        "resource_locked": (None, 0, 1, "false", [], {}),
        "commands": (None, False, 1, "read", {}, ["Read"], ["unknown"], [True], [0], [[]], [{}]),
    })
    yield {**base, "enabled": False, "commands": ["read"] * 511 + [None]}


def _ranking(rng):
    for _ in range(_RANDOM_CASES):
        palette = [_signed(rng), _signed(rng), -1, 0, 1]
        scores = [rng.choice(palette) for _ in range(rng.choice(_LENGTHS))]
        yield {"scores": scores, "threshold": rng.choice(palette),
               "limit": rng.choice((0, 1, len(scores), len(scores) + 1, _natural(rng)))}
    # Deliberately retain ascending, descending and separated ties. All lists
    # remain <=256 because the generated domain uses insertion sort.
    for size in (128, 256):
        for scores, threshold, limit in (
                (list(range(size)), -1, size),
                (list(range(size - 1, -1, -1)), 0, size),
                ([7] * size, 7, size // 2),
                ([(i * 17) % 13 - 6 for i in range(size)], 0, 17),
                ([_HUGE if i % 3 else -_HUGE for i in range(size)], -_HUGE, size + 1)):
            yield {"scores": scores, "threshold": threshold, "limit": limit}
    for scores, threshold, limit in (([], -_HUGE, _HUGE), ([1, 9, 9, -1, 9], 1, 2),
                                     ([-_HUGE, 0, _HUGE], _HUGE + 1, _HUGE),
                                     ([4, 2, 4, 9, 4], 4, 0)):
        yield {"scores": scores, "threshold": threshold, "limit": limit}
    base = {"scores": [2, 1, 2], "threshold": 1, "limit": 2}
    yield {**base, "ignored": {"scores": [False]}}
    yield from _malformed(base, {
        "scores": (None, False, 1, "1", {},
                   *([2, bad, 1] for bad in _WRONG_INTEGER)),
        "threshold": _WRONG_INTEGER,
        "limit": (-1, *_WRONG_INTEGER),
    })
    yield {**base, "limit": 0, "scores": [1] * 255 + [False]}


def _routing(rng):
    for _ in range(_RANDOM_CASES):
        workers = rng.randrange(1, 17)
        palette = [_signed(rng), _signed(rng), -1, 0, 1]
        yield {"workers": workers, "start": rng.randrange(workers),
               "jobs": [rng.choice(palette) for _ in range(rng.choice(_LENGTHS))]}
    for size in (128, 512):
        for workers, start in ((1, 0), (2, 1), (7, 6), (16, 0), (16, 15)):
            palette = (_HUGE, -_HUGE, 0, _HUGE, -1)
            yield {"workers": workers, "start": start,
                   "jobs": [palette[i % len(palette)] for i in range(size)]}
    for workers in (1, 7, 16):
        for size in (0, workers - 1, workers, workers + 1):
            yield {"workers": workers, "start": workers - 1, "jobs": [8, 8, -4] * (size // 3) + [8] * (size % 3)}
    base = {"workers": 3, "start": 2, "jobs": [8, 8, -4, 8]}
    yield {**base, "ignored": {"workers": 100}}
    yield from _malformed(base, {
        "workers": (-1, 0, 17, _HUGE, *_WRONG_INTEGER),
        "start": (-1, 3, _HUGE, *_WRONG_INTEGER),
        "jobs": (None, False, 1, "jobs", {},
                 *([0, bad, -1] for bad in _WRONG_INTEGER)),
    })
    yield {**base, "jobs": [0] * 511 + [False]}


# Explicit stable seeds, never hash(name) or the process-global random module.
_DOMAINS = {
    "invoice": (0x1A01CE, _invoice),
    "batch_admission": (0xBA7C11, _batch),
    "workflow": (0xF10A12, _workflow),
    "inventory_reservation": (0x1A7E13, _inventory),
    "ledger_commands": (0x1ED614, _ledger),
    "retry_schedule": (0xAE7A15, _retry),
    "telemetry_pipeline": (0x7E1E16, _telemetry),
    "access_policy": (0xACCE17, _policy),
    "ranked_selection": (0xAAAC18, _ranking),
    "round_robin": (0xA0BA19, _routing),
}


def stress_inputs(name: str):
    """Return unique bounded inputs for a known pair, or raise ValueError.

    These are domain values, including malformed ones, not malformed transport
    JSON. No expected result or domain implementation is computed here.
    """
    try:
        seed, generate = _DOMAINS[name]
    except KeyError:
        raise ValueError(f"Unknown stress project: {name}") from None
    return _unique(generate(Random(seed)))
