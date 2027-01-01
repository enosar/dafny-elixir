"""Independent retry specification, including the explicit 0..32 attempt domain."""
from itertools import product

from .common import integer


KEYS = ("base_delay", "cap", "max_attempts", "elapsed", "deadline", "outcomes")
NUMERIC = KEYS[:-1]


def expected(value):
    if (not isinstance(value, dict) or any(key not in value for key in KEYS)
            or any(not integer(value[key]) or value[key] < 0 for key in NUMERIC)
            or value["max_attempts"] > 32
            or not isinstance(value["outcomes"], list)
            or any(type(outcome) is not bool for outcome in value["outcomes"])):
        return {"status": "error", "reason": "invalid_retry_schedule"}

    delays = [min(value["cap"], value["base_delay"] * 2**index)
              for index in range(value["max_attempts"])]
    scheduled = []
    current = value["elapsed"]
    for delay in delays:
        current += delay
        if current > value["deadline"]:
            break
        scheduled.append(current)

    paired = list(zip(scheduled, value["outcomes"]))
    first_success = next((index for index, (_, outcome) in enumerate(paired) if outcome), None)
    consumed = len(paired) if first_success is None else first_success + 1
    attempted = [time for time, _ in paired[:consumed]]
    return {"status": "ok", "delays": delays, "scheduled": scheduled,
            "attempted": attempted, "succeeded": first_success is not None}


def inputs():
    # Exhaust all small boolean orders through length two against cap, zero,
    # deadline equality, expired schedules, and missing-outcome boundaries.
    outcome_lists = [list(bits) for size in range(3) for bits in product((False, True), repeat=size)]
    for base, cap, maximum, elapsed, deadline in product(
            (0, 1, 3), (0, 1, 4), (0, 1, 3), (0, 2), (0, 2, 7)):
        for outcomes in outcome_lists:
            yield dict(zip(KEYS, (base, cap, maximum, elapsed, deadline, outcomes)))

    for maximum in (2, 4, 31, 32):
        for success_at in (-1, 0, maximum - 1, maximum, maximum + 40):
            outcomes = [False] * (maximum + 64)
            if success_at >= 0:
                outcomes[success_at] = True
            yield dict(zip(KEYS, (1, 8, maximum, 3, 10**8, outcomes)))

    huge = 10**90
    for base, cap, elapsed, deadline in (
            (huge, huge * 3, huge, huge * 7),
            (huge, huge * 3, huge, huge * 7 - 1),
            (huge, huge * 2**40, 0, huge * (2**32 - 1)),
            (0, huge, huge, huge),
            (huge, 0, huge + 1, huge)):
        for outcomes in ([], [False] * 31 + [True], [True] + [False] * 70):
            yield dict(zip(KEYS, (base, cap, 32, elapsed, deadline, outcomes)))

    base = dict(zip(KEYS, (3, 10, 5, 2, 31, [False, False, True, False])))
    yield {**base, "ignored": {"metadata": True}}
    for key in KEYS:
        yield {name: item for name, item in base.items() if name != key}
    for key in NUMERIC:
        for bad in (-1, True, 1.0, "1", None, [], {}):
            yield {**base, key: bad}
    for bad in (33, 10**90):
        yield {**base, "max_attempts": bad}
    for bad in (None, False, 1, "true", {}, [0], [1], [None], [True, "unused"], [False, []]):
        yield {**base, "outcomes": bad}
    # The whole input is validated even if no outcome would be consumed.
    yield {**base, "max_attempts": 0, "outcomes": [True, 0]}
    yield {**base, "elapsed": 32, "outcomes": [False, None]}
    yield from (None, False, [], 17, "retry", {})
