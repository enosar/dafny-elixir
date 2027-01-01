"""Independent round-robin oracle and deterministic boundary/ordering cases."""

from itertools import product
import json

from .common import integer


def expected(value):
    invalid = {"status": "error", "reason": "invalid_round_robin"}
    if not isinstance(value, dict):
        return invalid
    if not all(key in value for key in ("workers", "start", "jobs")):
        return invalid
    workers, start, jobs = value["workers"], value["start"], value["jobs"]
    if (not integer(workers) or not 1 <= workers <= 16
            or not integer(start) or not 0 <= start < workers
            or not isinstance(jobs, list) or not all(integer(job) for job in jobs)):
        return invalid

    full_cycles, remainder = divmod(len(jobs), workers)
    # A complete cycle gives each worker one job; the remainder starts at start.
    loads = [full_cycles + int((worker - start) % workers < remainder)
             for worker in range(workers)]
    return {
        "status": "ok",
        "assignments": [[job, (start + index) % workers]
                        for index, job in enumerate(jobs)],
        "loads": loads,
        "next": (start + len(jobs)) % workers,
    }


def _candidates():
    # Exhaust every small ordering, including duplicate and signed job IDs.
    for workers in range(1, 5):
        for start in range(workers):
            for size in range(4):
                for jobs in product((-1, 0, 1), repeat=size):
                    yield {"workers": workers, "start": start, "jobs": list(jobs)}

    # Exercise every supported pool size and every possible cursor at rollover.
    for workers in range(1, 17):
        for start in range(workers):
            for size in (0, 1, workers - 1, workers, workers + 1, 2 * workers + 3):
                yield {"workers": workers, "start": start,
                       "jobs": [((index * 7) % 11) - 5 for index in range(size)]}

    huge = 10**100
    for workers, start in ((1, 0), (2, 1), (7, 6), (16, 0), (16, 15)):
        yield {"workers": workers, "start": start,
               "jobs": [huge, -huge, huge + 1, 0, -1, huge, -huge]}
        yield {"workers": workers, "start": start,
               "jobs": [huge if index % 3 == 0 else -index for index in range(513)]}
    yield {"workers": 3, "start": 2, "jobs": [8, 8, -4, 8],
           "ignored": {"anything": [True, None]}}

    yield from (None, False, True, 17, 1.0, "round_robin", [], {})
    valid = {"workers": 3, "start": 1, "jobs": [0, -1, 0]}
    for key in valid:
        yield {name: item for name, item in valid.items() if name != key}
    for workers in (None, False, True, 1.0, "3", [], {}, -1, 0, 17, huge):
        yield {**valid, "workers": workers}
    for start in (None, False, True, 0.0, "0", [], {}, -1, 3, huge):
        yield {**valid, "start": start}
    for jobs in (None, False, True, 0, "jobs", {}, [False], [True], [1.0],
                 [None], ["1"], [[]], [{}], [0, -1, 3.0, 4]):
        yield {**valid, "jobs": jobs}


def inputs():
    seen = set()
    for value in _candidates():
        key = json.dumps(value, sort_keys=True, separators=(",", ":"))
        if key not in seen:
            seen.add(key)
            yield value
